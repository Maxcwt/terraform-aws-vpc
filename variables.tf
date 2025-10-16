variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "vpc_cirdblock" {
    type    = string
    default = "172.20.0.0/16"
}

variable "vpc_name" {
    type    = string
    default = "main_vpc"
}

variable "tags" {
    type    = map(string)
    default = {
        Name        = "Terraform Demo"
        Owner       = "Your Name"
        Environment = "Dev"
        Project     = "Terraform Demo"
    }
}

variable "azs" {
    type    = map(any)
    description = "availability zones"
    default = {
        a = 0
        b = 1
    }

}