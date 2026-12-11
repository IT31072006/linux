# Đồ Án Môn Học: Linux & Phần Mềm Nguồn Mở
## Đề Tài: "Configure and Deploy DevOps Services in Linux"
**Hệ điều hành mục tiêu:** Ubuntu Server 22.04 / 24.04 LTS  
**Trọng tâm kỹ thuật:** Tập trung chuyên sâu vào **1 dịch vụ mã nguồn mở cốt lõi nhất trên Linux**:
- **Nginx Web Gateway & High Availability:** Reverse Proxy, cân bằng tải (`least_conn`), Rate Limiting chống DoS (`HTTP 429`), SSL/TLS (OpenSSL) và triển khai không gián đoạn (**Blue-Green Deployment** bằng tín hiệu `POSIX SIGHUP`).

*(Kèm ứng dụng mẫu FastAPI + PostgreSQL 16 để kiểm thử Proxy/Backup và bộ 6 Bash Scripts tự động hóa quản trị Linux).*

---

## 1. Cấu Trúc Thư Mục Dự Án (4 Containers)
```text
DoAnCuoiKi/
├── .gitea/workflows/deploy.yaml       # Pipeline CI/CD 2 giai đoạn (Gitea Actions)
├── .github/workflows/deploy.yaml      # Pipeline CI/CD 2 giai đoạn (GitHub Actions)
├── frontend/
│   └── index.html                     # Web Dashboard & DevOps Control Center
├── app/
│   ├── main.py                        # Sample FastAPI Backend kết nối PostgreSQL
│   ├── requirements.txt               # Thư viện Python phụ thuộc
│   ├── Dockerfile                     # Multi-stage Dockerfile chạy non-root user (UID 10001)
│   └── tests/test_main.py             # Unit Test Suite (pytest)
├── nginx/
│   ├── nginx.conf                     # Cấu hình lõi Nginx (epoll, rate limit zone, JSON log)
│   └── conf.d/
│       ├── 00-upstream.conf           # Dynamic Upstream chuyển mạch Blue <-> Green
│       └── app.conf                   # Reverse proxy, load balancing least_conn, OWASP headers
├── logs/
│   └── nginx/                         # Thư mục lưu access.log (JSON) và error.log của Nginx
├── scripts/
│   ├── setup_server.sh                # Hardening OS, UFW, Kernel sysctl, Docker, Crontab
│   ├── service_manager.sh             # CLI quản trị runtime (Cgroups stats, đổi port, reload SIGHUP)
│   ├── blue_green_deploy.sh           # Triển khai Blue-Green Zero-Downtime High Availability
│   ├── auto_backup.sh                 # Cronjob dump PostgreSQL, nén gzip, hash sha256, báo Telegram
│   ├── benchmark_stress.sh            # Tạo tải giả lập demo Nginx Rate Limiting (HTTP 429)
│   └── generate_ssl.sh                # Tạo chứng chỉ SSL/TLS self-signed với OpenSSL
├── docker-compose.yml                 # Orchestration 4 containers gọn nhẹ (Nginx, Blue, Green, Postgres)
├── .env.example                       # File mẫu biến môi trường
└── README.md
```

---

## 2. Hướng Dẫn Cài Đặt Nhanh

### Bước 1: Khởi tạo máy chủ Ubuntu Server (Chạy 1 lần duy nhất)
```bash
sudo bash scripts/setup_server.sh
```

### Bước 2: Khởi động hệ thống (4 Containers)
```bash
cp .env.example .env
./scripts/service_manager.sh start
```

### Bước 3: Kiểm tra trạng thái & tài nguyên Cgroups
```bash
./scripts/service_manager.sh status
```

---

## 3. Các Công Cụ Quản Trị Hệ Thống (Custom Bash Scripts)
- **Menu Quản trị:** `./scripts/service_manager.sh` (chạy interactive CLI hoặc truyền tham số)
- **Chuyển mạch Blue-Green:** `./scripts/blue_green_deploy.sh [tag]` hoặc `./scripts/service_manager.sh deploy-bg`
- **Đổi HTTP Port:** `./scripts/service_manager.sh set-port 8080`
- **Chuyển môi trường:** `./scripts/service_manager.sh switch-env staging`
- **Reload Nginx không gián đoạn:** `./scripts/service_manager.sh reload`
- **Giả lập Stress Test (Rate Limit 429):** `./scripts/benchmark_stress.sh`
- **Sao lưu PostgreSQL thủ công:** `./scripts/auto_backup.sh`
- **Tạo chứng chỉ SSL tự ký:** `./scripts/generate_ssl.sh`

---

## 4. Truy Cập Dịch Vụ
- **Web Dashboard & Control Center:** `http://<SERVER_IP>/` (hoặc `:8088` nếu cấu hình `HOST_HTTP_PORT=8088`)
- **Swagger API Interactive Docs:** `http://<SERVER_IP>/docs`
- **Healthcheck Probe:** `http://<SERVER_IP>/health`
- **PostgreSQL (cho pgAdmin 4):** `<SERVER_IP>:5433` (User: `postgres`, DB: `devops_db`)
