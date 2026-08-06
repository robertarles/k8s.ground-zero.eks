variable "cluster_name" {
  type        = string
  default     = "groundzero"
  description = "EKS cluster name."
}

variable "k8s_version" {
  type        = string
  default     = "1.29"
  description = "Kubernetes version requested from the EKS control plane."
}

variable "region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region (emulated)."
}

variable "account_id" {
  type        = string
  default     = "000000000000"
  description = "AWS account id (emulated)."
}

variable "floci_endpoint" {
  type        = string
  default     = "http://127.0.0.1:4566"
  description = "Floci emulator endpoint. Loopback — never expose."
}
