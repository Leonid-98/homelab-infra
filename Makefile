.PHONY: ansible-check ansible-apply terraform-init terraform-fmt terraform-plan

ansible-check:
	cd ansible && ansible-playbook site.yml --check --diff

ansible-apply:
	cd ansible && ansible-playbook site.yml

terraform-init:
	cd terraform && terraform init

terraform-fmt:
	cd terraform && terraform fmt -recursive

terraform-plan:
	cd terraform && terraform plan
