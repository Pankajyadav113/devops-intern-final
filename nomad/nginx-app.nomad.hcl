variable "image_tag" {
  type = string
}

job "nginx-app" {
  datacenters = ["dc1"]
  type = "service"

  update {
    max_parallel = 1
    min_healthy_time = "10s"
    healthy_deadline = "2m"
    auto_revert = true
  }

  group "web" {
    count = 1
    network {
      port "http" {
        to = 8080
      }
    }
    restart {
      attempts = 3
      interval = "5m"
      delay = "10s"
      mode = "fail"
    }
    reschedule {
      attempts = 3
      interval = "10m"
      delay = "15s"
      delay_function = "constant"
      unlimited = false
    }
    service {
      name = "nginx-app"
      port = "http"
      provider = "consul"
      check {
        type = "http"
        path = "/healthz"
        interval = "10s"
        timeout = "2s"
      }
    }
    task "nginx" {
      driver = "docker"
      config {
        image = "ghcr.io/pankajyadav113/devops-intern-final:${var.image_tag}"
        ports = ["http"]
      }
      resources {
        cpu = 100
        memory = 64
      }
    }
  }
}
