#!/bin/bash
echo 'Creating costmanagement_vars.yaml'
rm -rf ~/.ansible
ansible all -m setup -a 'gather_subset=!all'
cd ${WORKSPACE}/ocp4-playbooks-extras
cp examples/cmo_vars.yaml ocp_cmo_vars.yaml
sed -i "s|cost_management_enabled:.*$|cost_management_enabled: true|g" ocp_cmo_vars.yaml
sed -i "s|cost_management_directory:.*$|cost_management_directory: \"~/iqe-workspace-dev\"|g" ocp_cmo_vars.yaml
sed -i "s|cost_management_catalogsource_image:.*$|cost_management_catalogsource_image: \"${CMO_CATALOGSOURCE_IMAGE}\"|g" ocp_cmo_vars.yaml
sed -i "s|cost_management_cleanup:.*$|cost_management_cleanup: true|g" ocp_cmo_vars.yaml
sed -i "s|cost_management_setup:.*$|cost_management_setup: true|g" ocp_cmo_vars.yaml
sed -i "s|cost_management_test:.*$|cost_management_test: true|g" ocp_cmo_vars.yaml
cat ocp_cmo_vars.yaml
# Inventory Details
cp examples/inventory ./cmo_inventory
sed -i "s|localhost|${BASTION_IP}|g" cmo_inventory
sed -i 's/ansible_connection=local/ansible_connection=ssh/g' cmo_inventory
sed -i "s|ssh|ssh ansible_ssh_private_key_file=${WORKSPACE}/deploy/id_rsa|g" cmo_inventory
cat cmo_inventory
cat ansible.cfg
ansible-playbook -i cmo_inventory -e @ocp_cost_management_vars.yaml playbooks/ocp-cost-management.yml