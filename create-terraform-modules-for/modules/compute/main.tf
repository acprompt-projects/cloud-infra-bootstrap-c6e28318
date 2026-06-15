variable "name"                { type = string }
variable "vpc_id"              { type = string }
variable "private_subnet_ids"  { type = list(string) }
variable "instance_type"       { type = string; default = "t3.medium" }
variable "min_size"            { type = number; default = 2 }
variable "max_size"            { type = number; default = 6 }
variable "desired_size"        { type = number; default = 3 }
variable "ami_id"              { type = string }
variable "key_name"            { type = string; default = "" }
variable "bastion_sg_id"      { type = string }
variable "alb_sg_id"          { type = string; default = "" }
variable "user_data"           { type = string; default = "" }
variable "health_check_type"   { type = string; default = "ELB" }
variable "target_group_arns"   { type = list(string); default = [] }

data "aws_security_group" "default" {
  vpc_id = var.vpc_id
  name   = "default"
}

resource "aws_security_group" "this" {
  name_prefix = "${var.name}-compute-"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [var.bastion_sg_id]
  }

  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = compact([var.alb_sg_id])
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name}-compute-sg" }
}

resource "aws_launch_template" "this" {
  name_prefix            = "${var.name}-"
  image_id               = var.ami_id
  instance_type          = var.instance_type
  key_name               = var.key_name
  vpc_security_group_ids = [aws_security_group.this.id, data.aws_security_group.default.id]
  user_data              = var.user_data != "" ? base64encode(var.user_data) : null
  update_default_version = true

  monitoring { enabled = true }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-instance" }
  }
}

resource "aws_autoscaling_group" "this" {
  name                = "${var.name}-asg"
  min_size            = var.min_size
  max_size            = var.max_size
  desired_capacity    = var.desired_size
  vpc_zone_identifier = var.private_subnet_ids
  health_check_type   = var.health_check_type
  target_group_arns   = var.target_group_arns

  launch_template {
    id      = aws_launch_template.this.id
    version = aws_launch_template.this.latest_version
  }

  tag { key = "Name", value = "${var.name}-asg", propagate_at_launch = true }

  lifecycle { create_before_destroy = true }
}

resource "aws_autoscaling_policy" "scale_up" {
  name                   = "${var.name}-scale-up"
  scaling_adjustment     = 1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.this.name
}

resource "aws_autoscaling_policy" "scale_down" {
  name                   = "${var.name}-scale-down"
  scaling_adjustment     = -1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.this.name
}

output "asg_name"          { value = aws_autoscaling_group.this.name }
output "sg_id"             { value = aws_security_group.this.id }
output "launch_template_id" { value = aws_launch_template.this.id }