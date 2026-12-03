resource "aws_instance" "catalogue" {
  ami           = local.ami_id
  instance_type = var.instance_type
  vpc_security_group_ids = [local.catalogue_sg_id]
  subnet_id = local.private_subnet_ids

  tags = merge(
    local.common_tags,
  
    {
        Name = "${local.common_names_suffix}-catalogue"
    }
  
  )

}

resource "terraform_data" "catalogue" {
  triggers_replace = [
   aws_instance.catalogue.id
  ]


  connection {
    type     = "ssh"
    user     = "ec2-user"
    password = "DevOps321"
    host     = aws_instance.catalogue.private_ip
  }

  #terraform copy the file into the mongodb server
 provisioner "file" {
  source      = "catalogue.sh"
  destination = "/tmp/catalogue.sh"
 }

provisioner "remote-exec" {
    inline = [
      " chmod +x /tmp/catalogue.sh",
      "sudo sh /tmp/catalogue.sh catalogue ${var.environment_name}"

    ]
  }

}


resource "aws_ec2_instance_state" "catalogue_stopped" {
  instance_id = aws_instance.catalogue.id
  state       = "stopped"
  depends_on = [ aws_instance.catalogue ]


}


resource "aws_ami_from_instance" "catalogue" {
  name               = "${local.common_names_suffix}-catalogue-take-AMI"
  source_instance_id = aws_instance.catalogue.ami.id
  depends_on = [ aws_ec2_instance_state.catalogue_stopped ]

  tags = merge(
    local.common_tags,
         {
        Name = "${local.common_names_suffix}-catalogue-AMI"
    }
  
  )
  }



resource "aws_lb_target_group" "catalogue" {
  name     = "${local.common_names_suffix}-catalogue"
  port     = 8080
  protocol = "HTTP"
  vpc_id   = local.vpc_id
  deregistration_delay = 60  
  health_check {
  healthy_threshold = 2
  unhealthy_threshold = 3
  matcher =  "200-299"
  timeout = 2
  path = "/health"
  protocol = "HTTP"
  port = 8080
}

}

resource "aws_launch_template" "catalogue" {
  name = "${local.common_names_suffix}-catalogue"
  image_id = aws_ami_from_instance.catalogue.id

  instance_initiated_shutdown_behavior = "terminate"

  instance_type = "t2.micro"

  vpc_security_group_ids = [local.catalogue_sg_id]
  update_default_version = true

   #tags attached to instance 
  tag_specifications {
    resource_type = "instance"
   tags = merge(
    local.common_tags,
         {
        Name = "${local.common_names_suffix}-catalogue"
    }
  
  )
  }

    #tags attached to volume for instance created
  tag_specifications {
    resource_type = "volume"
   tags = merge(
    local.common_tags,
         {
        Name = "${local.common_names_suffix}-catalogue"
    }
  )
  }

   #tags attached to resource
 tags = merge(
    local.common_tags,
  
         {
        Name = "${local.common_names_suffix}-catalogue"
    }
  
  )
}


 
resource "aws_autoscaling_group" "catalogue" {
  name                      = "${local.common_names_suffix}-catalogue"
  max_size                  = 5
  min_size                  = 1
  health_check_grace_period = 100
  health_check_type         = "ELB"
  desired_capacity          = 1
  force_delete              = false
  launch_template {
    id      = aws_launch_template.catalogue.id
    version = aws_launch_template.catalogue.latest_version
  }

   target_group_arns = [ aws_lb_target_group.catalogue.arn ]
    vpc_zone_identifier       = [local.private_subnet_ids]

  dynamic "tag" {
    for_each = merge(
      local.common_tags,
      {
        Name = "${local.common_names_suffix}-catalogue"
      }
    )
    content {
      key =  tag.key
      value = tag.value
        propagate_at_launch = true
    }
  }

  timeouts {
    delete = "15m"
  }

}
   


resource "aws_autoscaling_policy" "catalogue" {
  autoscaling_group_name = aws_autoscaling_group.catalogue.name
  name                   = "${local.common_names_suffix}-catalogue"
   policy_type            = "TargetTrackingScaling"
    target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = 75.0
  }
}

resource "aws_lb_listener_rule" "catalogue" {
  listener_arn = local.backend_alb_listener_arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.catalogue.arn
  }

  condition {
    host_header {
      values = ["catalogue.backend-alb-${var.environment_name}.${var.domain_name}"]
    }
  }
}



#  resource "terraform_data" "catalogue" {
#   triggers_replace = [
#    aws_instance.catalogue.id
#   ]

#  depends_on = [ aws_autoscaling_policy.catalogue]


#  provisioner "local-exec" {
#      command = "aws ec2 terminate-instances --instance-ids ${aws_ec2_instance_state_catalogue_stopped.id}"

#   }

#  }
