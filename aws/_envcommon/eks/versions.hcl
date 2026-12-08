# EKS add-on builds pinned per Kubernetes version - data, not a component.
# Read by the cluster and addons components: a cluster takes the line of the
# kubernetes_version in its cluster.hcl, so an add-on version moves with the
# cluster version, one environment at a time.
#
# Upgrading a cluster to a new version: add its line here first (a missing
# line fails every unit of that cluster at parse time), then change
# kubernetes_version in cluster.hcl. Changing a build here plans every unit of
# every cluster (each parses the cluster unit, its dependency, which reads
# this file); only the cluster and addons units of clusters on that version
# change.
#
# Builds: aws eks describe-addon-versions --kubernetes-version <version> --addon-name <name>
locals {
  addons = {
    "1.37" = {
      # Installed with the control plane, before any node (cluster unit)
      vpc-cni                = "v1.23.2-eksbuild.1"
      kube-proxy             = "v1.37.0-eksbuild.19"
      eks-pod-identity-agent = "v1.4.0-eksbuild.4"

      # Need running nodes (addons unit, after the node groups)
      coredns            = "v1.14.7-eksbuild.11"
      aws-ebs-csi-driver = "v1.67.0-eksbuild.1"
      metrics-server     = "v0.9.1-eksbuild.2"
    }
  }
}
