# Deregister any AMIs outside of local.recent_amis_arm64 and
# local.recent_amis_x86_64, but first verify that they no longer have
# launch permissions associated with them.
resource "terraform_data" "ami_janitor" {
  for_each = setunion(setsubtract(toset(data.aws_ami_ids.historical_amis_arm64.ids), local.recent_amis_arm64), setsubtract(toset(data.aws_ami_ids.historical_amis_x86_64.ids), local.recent_amis_x86_64))

  # This depends_on block helps make sure that the AMI launch
  # permission resources are created *before* the provisioners run.
  #
  # Terraform may run this provisioner concurrently with the removal
  # of a module instance when an AMI ages out of the recent set.  The
  # check can therefore potentially observe the old permission and
  # skip cleanup, leaving the AMI until a later apply. We accept this
  # (very minor) caveat rather than attempting to explicitly sequence
  # cleanup after both launch-permission modules (and account for AWS
  # propagation) in order to force the newly stale AMI to be handled
  # deterministically.
  depends_on = [
    module.ami_launch_permission_arm64,
    module.ami_launch_permission_x86_64,
  ]

  triggers_replace = {
    # This forces the provisioner to run every time this Terraform
    # code is run.
    always_run = timestamp()
    ami_id     = each.value
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<EOT
      echo "Starting AMI launch permission validation check..."

      # See providers.tf for the definition of these local variables
      export AWS_PROFILE=${local.aws_profile_for_default_provider}
      export AWS_REGION=${local.aws_region_for_default_provider}

      # Extract launch permissions
      if ! permissions=$(aws ec2 describe-image-attribute --image-id "${self.triggers_replace.ami_id}" --attribute launchPermission --query 'LaunchPermissions[*]' --output text); then
        echo "Unable to inspect launch permissions for AMI ${self.triggers_replace.ami_id}; refusing to deregister it." >&2
        # Just exit cleanly and let this action be retried later.
        #
        # According to Claudeaux, "A transient
        # describe-image-attribute failure (throttling, or an AMI
        # deregistered out-of-band between plan and apply) exits 1 and
        # aborts the entire apply. With timestamp() re-running every
        # stale-AMI instance on each apply at Terraform's default
        # parallelism of 10, a large first-run backlog invites exactly
        # that throttling. Skipping is already the fail-safe outcome
        # here, so logging and exiting 0 on a failed describe - or a
        # brief retry - would keep one throttled call from torpedoing
        # an image-publication run."
        exit 0
      fi

      # If no external accounts are attached, drop the AMI and its
      # snapshots in one go.
      if [ -z "$permissions" ] || [ "$permissions" == "None" ]; then
        echo "Deregistering AMI ${self.triggers_replace.ami_id} and purging backing snapshots because no launch permissions are attached."

        # Note that the AWS CLI option --delete-associated-snapshots
        # handles snapshot deletion automatically.  This is a 2024
        # addition to the AWS CLI, so this command will fail for older
        # versions.
        aws ec2 deregister-image --image-id "${self.triggers_replace.ami_id}" --delete-associated-snapshots
      else
        echo "Skipping AMI ${self.triggers_replace.ami_id} because active launch permissions were found."
      fi
    EOT
  }
}
