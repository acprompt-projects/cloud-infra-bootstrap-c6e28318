variable "name"              { type = string }
variable "vpc_id"            { type = string }
variable "subnet_ids"        { type = list(string) }
variable "engine"            { type = string; default = "aurora-postgresql" }
variable "engine_version"    { type = string; default = "15.4" }
variable "instance_class"    { type = string; default = "db.r6g.large" }
variable "allocated_storage" { type = number; default = 100 }
variable "db_name"           { type = string }
variable "db_username"       { type = string; default = "dbadmin" }
variable "db_password"       { type = string; sensitive = true }
variable "bastion_sg_id"    { type = string }
variable "compute_sg_id"    { type = string }

resource "aws_db_subnet_group" "this" {
  name       = "${var.name}-db-subnet"
  subnet_ids = var.subnet_ids
  tags       = { Name = "${var.name}-db-subnet-group" }
}

resource "aws_security_group" "this" {
  name_prefix = "${var.name}-db-"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [var.compute_sg_id, var.bastion_sg_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name}-db-sg" }
}

resource "aws_kms_key" "this" {
  description             = "${var.name} RDS encryption key"
  deletion_window_in_days = 14
  enable_key_rotation     = true
  tags                    = { Name = "${var.name}-db-key" }
}

resource "aws_rds_cluster" "this" {
  cluster_identifier              = "${var.name}-cluster"
  engine                          = var.engine
  engine_version                  = var.engine_version
  database_name                   = var.db_name
  master_username                 = var.db_username
  master_password                 = var.db_password
  db_subnet_group_name            = aws_db_subnet_group.this.name
  vpc_security_group_ids          = [aws_security_group.this.id]
  storage_encrypted               = true
  kms_key_id                      = aws_kms_key.this.arn
  enable_http_endpoint            = false
  skip_final_snapshot             = false
  final_snapshot_identifier       = "${var.name}-final-snapshot"
  backup_retention_period         = 14
  preferred_backup_window         = "03:00-04:00"
  preferred_maintenance_window    = "sun:04:00-sun:05:00"
  deletion_protection             = true
  iam_database_authentication_enabled = true

  tags = { Name = "${var.name}-db-cluster" }
}

resource "aws_rds_cluster_instance" "this" {
  count                        = 2
  identifier                   = "${var.name}-instance-${count.index}"
  cluster_identifier           = aws_rds_cluster.this.id
  engine                       = var.engine
  engine_version               = var.engine_version
  instance_class               = var.instance_class
  promotion_tier               = count.index == 0 ? 0 : 1
  copy_tags_to_snapshot        = true
  performance_insights_enabled = true

  tags = { Name = "${var.name}-db-instance-${count.index}" }
}

output "cluster_endpoint"  { value = aws_rds_cluster.this.endpoint }
output "cluster_reader"    { value = aws_rds_cluster.this.reader_endpoint }
output "cluster_port"      { value = aws_rds_cluster.this.port }
output "sg_id"             { value = aws_security_group.this.id }