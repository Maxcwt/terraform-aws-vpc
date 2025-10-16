terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "5.99.1"
    }
  }
}
### Module Main

provider "aws" {
  region = var.aws_region
}

resource "aws_vpc" "main" {
  cidr_block = var.vpc_cirdblock
  tags = merge(
    var.tags,
     {
       Name = "${var.vpc_name}-vpc"
       Terraform = "true"
     }
  )
}

resource "aws_subnet" "public" {
  for_each = var.azs
  vpc_id = aws_vpc.main.id
  cidr_block = cidrsubnet(aws_vpc.main.cidr_block, 4, each.value )
  availability_zone = "${var.aws_region}${each.key}"
  map_public_ip_on_launch = true
  tags = {
      Name = "${var.vpc_name}-public-${var.aws_region}${each.key}"
      Terraform = "true"
  }
}

resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.vpc_name}-igw"
  }
}

resource "aws_subnet" "private" {
  for_each = var.azs
  vpc_id = aws_vpc.main.id
  cidr_block = cidrsubnet(aws_vpc.main.cidr_block, 4, 15-each.value )
  availability_zone = "${var.aws_region}${each.key}"
  map_public_ip_on_launch = false
  tags = {
    Name = "${var.vpc_name}-private-${var.aws_region}${each.key}"
    Terraform = "true"
  }
}

resource "aws_eip" "nat" {
  for_each = var.azs
  domain   = "vpc"

  tags = {
    Name = "${var.vpc_name}-eip-nat-${var.aws_region}${each.key}"
  }
}

resource "aws_nat_gateway" "this" {
  for_each      = var.azs
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id

  depends_on = [aws_internet_gateway.gw]

  tags = {
    Name = "${var.vpc_name}-nat-${var.aws_region}${each.key}"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  tags = { Name = "${var.vpc_name}-public" }
}

resource "aws_route" "public_default_inet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.gw.id
}

resource "aws_route_table_association" "public" {
  for_each       = var.azs
  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public.id
}


resource "aws_route_table" "private" {
  for_each = var.azs
  vpc_id   = aws_vpc.main.id
  tags = { Name = "${var.vpc_name}-private-${var.aws_region}${each.key}" }
}

resource "aws_route" "private_default_via_nat" {
  for_each               = var.azs
  route_table_id         = aws_route_table.private[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[each.key].id
}

resource "aws_route_table_association" "private" {
  for_each       = var.azs
  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = aws_route_table.private[each.key].id
}

resource "aws_instance" "web" {
  ami                    = "ami-08982f1c5bf93d976" # us-east-1
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public["a"].id
  vpc_security_group_ids = [aws_security_group.web.id]
  associate_public_ip_address = true
  # (Optionnel) clé SSH
  key_name = "zertgyhj"

  user_data = <<-EOF
    #!/bin/bash
    yum -y install httpd
    echo "Hello from PUBLIC $(hostname)" > /var/www/html/index.html
    systemctl enable --now httpd
  EOF

  tags = { Name = "${var.vpc_name}-web" }
  provisioner "local-exec" { command = "echo ${self.public_ip} > public_ip.txt" }
}

resource "aws_instance" "web_private" {
  ami                    = "ami-08982f1c5bf93d976"
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.private["a"].id
  vpc_security_group_ids = [aws_security_group.web_private.id]
  associate_public_ip_address = false

  key_name = "zertgyhj"   # <-- ajoute ceci

  user_data = <<-EOF
    #!/bin/bash
    yum -y install curl
    curl -s https://ifconfig.me > /tmp/public_ip_seen_from_private.txt
  EOF

  tags = { Name = "${var.vpc_name}-web-private" }

  lifecycle {
    create_before_destroy = true
  }
}


resource "aws_security_group" "web" {
  name        = "web"
  description = "Allow SSH/HTTP"
  vpc_id      = aws_vpc.main.id
  tags = { Name = "${var.vpc_name}-sg-web" }
}

resource "aws_vpc_security_group_ingress_rule" "web_ssh" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = "0.0.0.0/0" # (mieux: ton IP)
}

resource "aws_vpc_security_group_ingress_rule" "web_http" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "web_all_out" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}


resource "aws_security_group" "web_private" {
  name        = "web-private"
  description = "Private instance SG"
  vpc_id      = aws_vpc.main.id
  tags = { Name = "${var.vpc_name}-sg-web-private" }
}

resource "aws_vpc_security_group_ingress_rule" "private_ssh_from_public" {
  security_group_id            = aws_security_group.web_private.id
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_egress_rule" "private_all_out" {
  security_group_id = aws_security_group.web_private.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}