variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  type    = string
  default = "blitz-chat"
}

variable "image_tag" {
  type    = string
  default = "latest"
}

variable "db_username" {
  type    = string
  default = "blitz_chat"
}

variable "db_password" {
  type      = string
  sensitive = true
}

variable "phx_host" {
  type = string
}

variable "metrics_token" {
  type      = string
  sensitive = true
}

variable "secret_key_base" {
  type      = string
  sensitive = true
}
