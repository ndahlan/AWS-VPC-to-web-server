# 1. Terraform & AWS Provider Setup
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "ap-southeast-1" # You can change this to your preferred region
}

# 2. Create the VPC
resource "aws_vpc" "main_vpc" {
  cidr_block           = "10.10.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "rivcrest01-vpc"
  }
}

# 3. Create the Public Subnet
resource "aws_subnet" "public_subnet" {
  vpc_id                  = aws_vpc.main_vpc.id
  cidr_block              = "10.10.1.0/24"
  availability_zone       = "ap-southeast-1a"
  map_public_ip_on_launch = true # Gives resources in this subnet a public IP

  tags = {
    Name = "rivcrest01-public-subnet"
  }
}

# 4. Create the Private Subnet
resource "aws_subnet" "private_subnet" {
  vpc_id                  = aws_vpc.main_vpc.id
  cidr_block              = "10.10.2.0/24"
  availability_zone       = "ap-southeast-1b" # Spread across a different zone for high availability
  map_public_ip_on_launch = false         # Resources here remain hidden from the internet

  tags = {
    Name = "rivcrest01-private-subnet"
  }
}

# attaching Internet Gateway to the VPC
# 5. Create the Internet Gateway
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main_vpc.id

  tags = {
    Name = "rivcrest01-igw"
  }
}

# 6. Create a Public Route Table
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.main_vpc.id

  # This route sends all traffic (0.0.0.0/0) out through the Internet Gateway
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "rivcrest01-public-rt"
  }
}

# 7. Associate the Public Route Table with the Public Subnet
resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public_subnet.id
  route_table_id = aws_route_table.public_rt.id
}

# creating the .pem file
# 8. Generate a Secure Private Key (4096-bit RSA)
resource "tls_private_key" "generated_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# 9. Upload the Public Key Component to AWS
resource "aws_key_pair" "deployer_key" {
  key_name   = "rivcrest01-terraform-key" # The name visible in your AWS Console
  public_key = tls_private_key.generated_key.public_key_openssh
}

# 10. Save the Private Key Locally as a .pem File
resource "local_file" "private_key_pem" {
  content         = tls_private_key.generated_key.private_key_pem
  filename        = "${path.module}/rivcrest01-terraform-key.pem"
  file_permission = "0400" # Sets secure read-only permissions automatically
}


# creating security group

# 11. Create a Security Group inside your custom VPC
resource "aws_security_group" "ec2_security_group" {
  name        = "rivcrest01-ssh-security-group"
  description = "Security group allowing SSH access"
  vpc_id      = aws_vpc.main_vpc.id # Ties the firewall strictly to your new VPC

  # Inbound Rule: Allow SSH (Port 22) from absolutely anywhere
  ingress {
    description = "Allow SSH from anywhere"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Open to all. Change to your public IP for tight security.
  }

# ADD THIS NEW HTTP RULE BLOCK
  ingress {
    description = "Allow HTTP web traffic"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Allows anyone on the internet to view your web page
  }
  
  # Outbound Rule: Allow all internet-bound traffic from the server
  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # "-1" means all protocols (TCP, UDP, ICMP, etc.)
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "rivcrest01-security-group allowing ssh"
  }
}


#launch ec2 instance
# 12. Deploy the EC2 Instance
resource "aws_instance" "new-ec2-instance" {
  ami                    = "ami-095bd4a11ce8746c0" # Amazon Linux 2023 AMI for ap-southeast-1
  instance_type          = "t3.micro"             # Free-tier eligible instance type
  subnet_id              = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.ec2_security_group.id]
  key_name               = aws_key_pair.deployer_key.key_name

  tags = {
    Name = "rivcrest01-ec2-linux"
  }
}

# 13. Output the Public IP to your terminal
output "instance_public_ip" {
  value       = aws_instance.new-ec2-instance.public_ip
  description = "The public IP address of rivcrest01-ec2-linux instance."
}

#launch a new instance for web server (optional)
# 14. Launch a Brand-New, Separate Web Server Instance
resource "aws_instance" "rivcrest01-web_server" {
  ami                    = "ami-095bd4a11ce8746c0" 
  instance_type          = "t3.micro"             
  subnet_id              = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.ec2_security_group.id]
  key_name               = aws_key_pair.deployer_key.key_name

  # This script runs only on this new instance upon its first boot
  user_data = <<-EOF
              #!/bin/bash
              dnf update -y
              dnf install -y httpd
              systemctl start httpd
              systemctl enable httpd
              echo "<h1>Welcome to rivcrest01 Web Server!</h1>" > /var/www/html/index.html
              EOF

  tags = {
    Name = "rivcrest01-Web-Server"
  }
}

# 15. Output the New Web Server's Public IP
output "rivcrest01_web_server_public_ip" {
  value       = aws_instance.rivcrest01-web_server.public_ip
  description = "The public IP address of rivcrest01 web server."
}
