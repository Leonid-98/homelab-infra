# Convenience wrappers for local validation only.
# The real workflows (bootstrap, import, deploy) are documented in README.md —
# deliberately not hidden behind make targets.

TF_DIR      := terraform
ANSIBLE_DIR := ansible

.PHONY: check tf-fmt tf-validate ansible-syntax ansible-lint

## Run every local check
check: tf-fmt tf-validate ansible-syntax

tf-fmt:
	terraform -chdir=$(TF_DIR) fmt -check -recursive

tf-validate:
	terraform -chdir=$(TF_DIR) init -backend=false -input=false >/dev/null
	terraform -chdir=$(TF_DIR) validate

ansible-syntax:
	cd $(ANSIBLE_DIR) && ansible-playbook --syntax-check site.yml

ansible-lint:
	cd $(ANSIBLE_DIR) && ansible-lint site.yml
