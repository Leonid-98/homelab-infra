# Semaphore with this repo's Ansible collections baked in, so a task run
# never reaches galaxy.ansible.com. Built from the repository root as its
# context (see compose.yaml) to reach ../requirements.yml.
ARG SEMAPHORE_VERSION
FROM semaphoreui/semaphore:${SEMAPHORE_VERSION}

USER root

# /usr/share/ansible/collections is already a default collections path, so
# no ANSIBLE_COLLECTIONS_PATH is needed at run time. This overrides the
# older community.docker that the base image bundles inside its Ansible
# venv (5.1.0 at the time of writing).
#
# Semaphore ALSO runs ansible-galaxy against the clone's requirements.yml on
# a template's first run, into a per-template home that takes precedence
# over this. That copy is the one that actually executes; this layer is the
# floor, and keeps the image self-consistent if the root requirements.yml
# ever moves.
COPY requirements.yml /tmp/requirements.yml
RUN ansible-galaxy collection install -r /tmp/requirements.yml \
      -p /usr/share/ansible/collections \
 && rm /tmp/requirements.yml

USER semaphore
