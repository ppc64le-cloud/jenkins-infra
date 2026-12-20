#!/bin/bash

echo 'Creating var.yaml'
rm -rf ~/.ansible
ansible all -m setup -a 'gather_subset=!all'
cd ${WORKSPACE}/ocp4-playbooks-extras 

# Directory on the bastion where the role writes e2e-output.txt and e2e-summary.txt
COO_RESULTS_DIR="/root/coo-results"

cp examples/ocp_coo_vars.yaml coo_vars.yaml
sed -i \
-e "s|coo_operator_deploy:.*$|coo_operator_deploy: true|g" \
-e "s|coo_cleanup:.*$|coo_cleanup: false|g" \
-e "s|enable_coo_stack:.*$|enable_coo_stack: true|g" \
-e "s|enable_logging_uiplugin:.*$|enable_logging_uiplugin: true|g" \
-e "s|enable_distributed_tracing_uiplugin:.*$|enable_distributed_tracing_uiplugin: true|g" \
-e "s|enable_troubleshootingpanel_uiplugin:.*$|enable_troubleshootingpanel_uiplugin: true|g" \
-e "s|enable_monitoring_uiplugin:.*$|enable_monitoring_uiplugin: true|g" \
-e "s|enable_perses_dashboard:.*$|enable_perses_dashboard: true|g" \
-e "s|coo_catalogsource_image:.*$|coo_catalogsource_image: \"${COO_CATALOGSOURCE_IMAGE}\"|" \
-e "s|coo_enable_global_secret:.*$|coo_enable_global_secret: false|g" \
coo_vars.yaml
# The example file may not end with a newline, so start on a new line
printf '\ncoo_results_dir: "%s"\n' "${COO_RESULTS_DIR}" >> coo_vars.yaml

cat coo_vars.yaml

cp examples/inventory ./coo-inventory

sed -i "s|localhost|${BASTION_IP}|g" coo-inventory
sed -i 's/ansible_connection=local/ansible_connection=ssh/g' coo-inventory
sed -i "s|ssh|ssh ansible_ssh_private_key_file=${WORKSPACE}/deploy/id_rsa|g" coo-inventory
cat coo-inventory

# Loki secret required by the logging UIPlugin (role checks that lokicred-secret exists)
ssh -i ${WORKSPACE}/deploy/id_rsa root@${BASTION_IP} <<EOF
oc get ns openshift-logging >/dev/null 2>&1 || oc create ns openshift-logging

oc create secret generic lokicred-secret \
  --from-literal=endpoint=https://s3.jp-tok.cloud-object-storage.appdomain.cloud \
  --from-literal=region=jp-tok \
  --from-literal=bucketnames=cos-standard-upi-validation \
  --from-literal=access_key_id=${COS_STANDARD_KEY} \
  --from-literal=access_key_secret=${COS_STANDARD_SECRET} \
  -n openshift-logging \
  --dry-run=client -o yaml | oc apply -f -
EOF

# Install dependency
python3 -m pip install --break-system-packages kubernetes openshift

ansible-playbook  -i coo-inventory -e @coo_vars.yaml playbooks/ocp-coo.yml -vvv
rc=$?
# Note: the role's e2e.yaml archives /tmp/coo_logs and fetches it to deploy/coo_testoutput.tar.gz automatically

# Debug info for a failed run: collected from the bastion, printed here and saved
# to deploy/coo-e2e-debug.txt (archived by the pipeline). Never changes the exit code.
if [ $rc -ne 0 ]; then
  echo "=================== COO DEBUG (ansible-playbook rc=$rc) ==================="
  ssh -i ${WORKSPACE}/deploy/id_rsa -o StrictHostKeyChecking=no root@${BASTION_IP} 'bash -s' <<'DEBUG_EOF' 2>&1 | tee ${WORKSPACE}/deploy/coo-e2e-debug.txt
NS=openshift-cluster-observability-operator
run() { echo; echo "----- $*"; "$@" 2>&1 || true; }

run oc get clusterversion
run oc get co --no-headers
run oc get nodes
run oc get imagedigestmirrorset idms-coo
run oc get catalogsource -n openshift-marketplace
run oc get pods -n openshift-marketplace -l olm.catalogSource=coo -o wide
echo; echo "----- catalogsource coo connection state"
oc get catalogsource coo -n openshift-marketplace -o jsonpath='{.status.connectionState.lastObservedState}{"\n"}' 2>&1 || true
echo; echo "----- describe catalog pod (tail)"
oc describe pod -n openshift-marketplace -l olm.catalogSource=coo 2>&1 | tail -40 || true
run oc get packagemanifest cluster-observability-operator
echo; echo "----- packagemanifest channels"
oc get packagemanifest cluster-observability-operator -o jsonpath='{.status.catalogSource}{" default="}{.status.defaultChannel}{" channels="}{.status.channels[*].name}{"\n"}' 2>&1 || true

run oc get subscription -n $NS
run oc get installplan -n $NS
run oc get csv -n $NS
run oc get operatorgroup -n $NS
echo; echo "----- describe subscription"
oc describe subscription cluster-observability-operator -n $NS 2>&1 | tail -40 || true
run oc get pods -n $NS -o wide
run oc get events -n $NS --sort-by=.lastTimestamp

# Bundle unpack: OLM runs the unpack Job/pod in openshift-marketplace. Subscription
# condition BundleUnpacking=True means this is stuck (e.g. ImagePullBackOff on the bundle image).
run oc get jobs -n openshift-marketplace
run oc get pods -n openshift-marketplace -o wide
echo; echo "----- non-Running pods in openshift-marketplace (describe, tail)"
for p in $(oc get pods -n openshift-marketplace --no-headers 2>/dev/null | awk '$3!="Running" && $3!="Completed"{print $1}'); do
  echo "=== $p"; oc describe pod $p -n openshift-marketplace 2>&1 | tail -25 || true
done
run oc get events -n openshift-marketplace --sort-by=.lastTimestamp
run oc get imagedigestmirrorset
run oc get imagetagmirrorset
echo; echo "----- registry hosts in cluster pull-secret (names only)"
oc get secret pull-secret -n openshift-config -o jsonpath='{.data.\.dockerconfigjson}' 2>/dev/null | base64 -d 2>/dev/null | grep -o '"[a-zA-Z0-9.:_-]*\.[a-zA-Z0-9.:_-]*":{' | tr -d '":{' || true
echo; echo "----- olm-operator / catalog-operator logs (tail)"
oc logs -n openshift-operator-lifecycle-manager deploy/catalog-operator --tail=30 2>&1 || true
oc logs -n openshift-operator-lifecycle-manager deploy/olm-operator --tail=30 2>&1 || true

run oc get uiplugin
run oc get pods -n openshift-logging
run oc get secret lokicred-secret -n openshift-logging
run oc get pods -n coo-e2e
run ls -la /tmp/coo_logs /root/coo-results
DEBUG_EOF
  echo "=================== END COO DEBUG ==================="
fi

# Bring the e2e results written by the role (coo_results_dir) back to the Jenkins workspace
for f in e2e-output.txt e2e-summary.txt; do
  scp -i ${WORKSPACE}/deploy/id_rsa -o StrictHostKeyChecking=no root@${BASTION_IP}:${COO_RESULTS_DIR}/${f} ${WORKSPACE}/deploy/coo-${f} || echo "Could not fetch ${f}"
done
cat ${WORKSPACE}/deploy/coo-e2e-summary.txt 2>/dev/null

exit $rc
