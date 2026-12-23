#!/bin/bash

if [ -z "${SPO_CATALOGSOURCE_IMAGE:-}" ]; then
    echo "ERROR: SPO_CATALOGSOURCE_IMAGE is empty. IndexImage must be provided."
    exit 1
fi

echo 'Creating spo_vars.yaml'
rm -rf ~/.ansible
ansible all -m setup -a 'gather_subset=!all'
cd ${WORKSPACE}/ocp4-playbooks-extras

cp examples/spo_vars.yaml spo_vars.yaml
sed -i "s|spo_enabled:.*$|spo_enabled: true|g" spo_vars.yaml
sed -i "s|spo_catalogsource_image:.*$|spo_catalogsource_image: ${SPO_CATALOGSOURCE_IMAGE}|g" spo_vars.yaml
sed -i "s|spo_upgrade_channel:.*$|spo_upgrade_channel: release-alpha-rhel-8|g" spo_vars.yaml
sed -i "s|quay_username:.*$|quay_username: ${QUAY_USER}|g" spo_vars.yaml
sed -i "s|quay_token:.*$|quay_token: ${QUAY_TOKEN}|g" spo_vars.yaml
sed -i "s|openshift_test_private_validation:.*$|openshift_test_private_validation: true|g" spo_vars.yaml
sed -i "s|openshift_test_private_golang_tarball:.*$|openshift_test_private_golang_tarball: ${GOLANG_TARBALL}|g" spo_vars.yaml
sed -i "s|openshift_test_private_git_branch:.*$|openshift_test_private_git_branch: ${E2E_TESTS_BRANCH:-main}|g" spo_vars.yaml
sed -i "s|spo_testcase_filters:.*$|spo_testcase_filters: Security_Profiles_Operator|g" spo_vars.yaml

cat spo_vars.yaml
#Inventory Details
cp examples/inventory ./spo_inventory
sed -i "s|localhost|${BASTION_IP}|g" spo_inventory
sed -i 's/ansible_connection=local/ansible_connection=ssh/g' spo_inventory
sed -i "s|ssh|ssh ansible_ssh_private_key_file=${WORKSPACE}/deploy/id_rsa|g" spo_inventory
cat spo_inventory
cat ansible.cfg

export GITHUB_USERNAME="$GITHUB_USER"
export GITHUB_ACCESS_TOKEN="$GITHUB_TOKEN"
ansible-playbook  -i spo_inventory -e @spo_vars.yaml playbooks/ocp-spo.yml
