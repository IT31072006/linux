# Báo Cáo Kỹ Thuật Dự Án: Configure and Deploy DevOps Services in Linux

---

## 1. Tổng Quan & Phạm Vi Đề Tài

- **Tên đề tài:** Configure and Deploy DevOps Services in Linux (Đồ án môn học: Linux & Phần mềm Nguồn mở).
- **Hệ điều hành mục tiêu:** Ubuntu Server 22.04 / 24.04 LTS.
- **Định hướng tập trung chuyên sâu (1 Dịch vụ Cốt lõi):** Nhằm tránh dàn trải nhiều công cụ gây phân tán, hệ thống được tinh gọn tối đa để tập trung làm chủ **1 dịch vụ DevOps mã nguồn mở quan trọng nhất trên Linux**:
  - **Nginx Web Gateway & High Availability:** Cấu hình Reverse Proxy hiệu năng cao (`epoll`), cân bằng tải (`least_conn`), chống quá tải bằng Rate Limiting (`HTTP 429`), bảo mật header OWASP, SSL/TLS (OpenSSL) và triển khai nâng cấp không gián đoạn (**Blue-Green Deployment** thông qua tín hiệu nhân Linux `POSIX SIGHUP`).
- **Thành phần hỗ trợ & Tự động hóa Linux:**
  - **Sample Application & Database:** `FastAPI` (`app_blue`, `app_green`) + `PostgreSQL 16` (`db`) đóng vai trò mục tiêu kiểm thử thực tế cho Nginx Proxy, Blue-Green Switch và bài toán sao lưu dữ liệu.
  - **6 Bash Scripts chuẩn POSIX (`set -euo pipefail`):** Tự động hóa hardening Ubuntu (`sysctl`, `UFW`), quản trị runtime (`docker stats`, `ss -tulpn`), chuyển mạch Blue-Green và sao lưu PostgreSQL qua `crontab`.

---

## 2. Kiến Trúc Tổng Thể & Điều Phối Container (4 Containers)

Hệ thống vận hành siêu gọn nhẹ với chỉ **4 container services** phân tách trên **2 Docker bridge networks** và **1 named volume** trong [docker-compose.yml](docker-compose.yml):

```mermaid
flowchart LR
    Client["Client / Browser"] -->|HTTP :80| Nginx["devops_nginx\n(Dịch vụ trọng tâm: Nginx 1.25)"]

    subgraph frontend_net ["devops_frontend_net (Bridge)"]
        Nginx -->|Static SPA| Frontend["/usr/share/nginx/html\n(frontend/index.html)"]
        Nginx -->|"upstream backend_service\n(Blue-Green Dynamic)"| AppBlue["devops_app_blue\n(Sample API :8001)"]
        Nginx -.->|"Standby / Target"| AppGreen["devops_app_green\n(Sample API :8002)"]
    end

    subgraph backend_net ["devops_backend_net (Internal: true)"]
        AppBlue -->|TCP 5432| DB[("devops_postgres\n(Sample DB: PostgreSQL 16)")]
        AppGreen -->|TCP 5432| DB
    end
```

### Danh mục 4 Containers & Giới hạn Linux Cgroups v2

| Vai trò | Service | Container Name | Image | Port Mapping | Giới hạn CPU / RAM | Mạng tham gia |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Dịch vụ chính** | `nginx` | `devops_nginx` | `nginx:1.25-alpine` | `${HOST_HTTP_PORT:-80}:80` | `0.5 CPU` / `256 MB` | `frontend_net` |
| *Sample App* | `app_blue` | `devops_app_blue` | `devops-app:1.0.0` | `127.0.0.1:8001:8000` | `1.0 CPU` / `512 MB` | `backend_net`, `frontend_net` |
| *Sample App* | `app_green` | `devops_app_green` | `devops-app:1.0.0` | `127.0.0.1:8002:8000` | `1.0 CPU` / `512 MB` | `backend_net`, `frontend_net` |
| *Sample DB* | `db` | `devops_postgres` | `postgres:16-alpine` | `${HOST_DB_PORT:-5433}:5432` | `1.0 CPU` / `512 MB` | `backend_net`, `frontend_net` |

**Điểm nổi bật về bảo mật & tài nguyên Linux:**
- **Cgroups Resource Limits:** Mỗi container đều có trần `cpus` và `memory` giúp ngăn tiến trình lỗi làm treo máy ảo Linux (OOM Killer).
- **Least Privilege & Network Isolation:** `app_blue`/`app_green` chạy dưới non-root user `appuser` (UID `10001`), chỉ bind cổng probe `8001`/`8002` về `127.0.0.1`; `backend_net` đặt `internal: true`.
- **Log Rotation:** Driver `json-file` giới hạn `max-size: "10m"`, `max-file: "3"` tránh đầy đĩa.

---

## 3. Dịch Vụ Trọng Tâm Duy Nhất: Nginx Gateway & High Availability

Tầng gateway được cấu hình tách bạch giữa nhân lõi ([nginx/nginx.conf](nginx/nginx.conf)), upstream động ([nginx/conf.d/00-upstream.conf](nginx/conf.d/00-upstream.conf)) và virtual host ([nginx/conf.d/app.conf](nginx/conf.d/app.conf)):

1. **Tối ưu I/O cấp nhân Linux:**
   - Kích hoạt `use epoll;` (cơ chế I/O multiplexing độ phức tạp $\mathcal{O}(1)$ của nhân Linux), `worker_processes auto;`, `worker_rlimit_nofile 65535;`, `worker_connections 2048;`, `multi_accept on;`.
   - Tối ưu truyền tải socket: `sendfile on;`, `tcp_nopush on;`, `tcp_nodelay on;`, nén `gzip` cấp độ `6`.
2. **Bảo mật Gateway & Rate Limiting chống DoS:**
   - `server_tokens off;` ẩn phiên bản Nginx, `client_max_body_size 10M;`.
   - Security Headers chuẩn OWASP: `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, `X-XSS-Protection: 1; mode=block`, `Referrer-Policy`.
   - **Rate Limiting:** `limit_req_zone $binary_remote_addr zone=api_limit_ip:10m rate=15r/s;` áp dụng `burst=10 nodelay` cho `/api/` và `burst=15 nodelay` cho `/`, tự động trả về JSON lỗi chuẩn hóa `HTTP 429 Too Many Requests` (kèm trang lỗi `502/503/504` thân thiện).
   - Lưu access log định dạng JSON (`production_json`) ghi nhận `request_time` và `upstream_response_time` ra `logs/nginx/access.log`.
3. **Chuyển mạch Blue-Green Zero-Downtime ([scripts/blue_green_deploy.sh](scripts/blue_green_deploy.sh)):**
   - Xác định node đang Active (`app_blue` hoặc `app_green`), khởi chạy node Idle còn lại với tag mới.
   - Thực hiện **5 lần HTTP Healthcheck Probe** vào `127.0.0.1:8001|8002/health`. Nếu lỗi sau 5 lần thử, tự động dừng node mới, giữ nguyên 100% lưu lượng trên node cũ và cảnh báo Telegram.
   - Nếu đạt chuẩn: ghi đè nguyên tử tệp [nginx/conf.d/00-upstream.conf](nginx/conf.d/00-upstream.conf), kiểm tra cú pháp bằng `nginx -t`, và gửi tín hiệu **`POSIX SIGHUP`** (`nginx -s reload`) để Nginx Master nạp cấu hình mới vào RAM và chuyển traffic với **0ms downtime**.
   - Thực hiện **Graceful Connection Draining (5s)** rồi mới `docker compose stop` node cũ để giải phóng bộ nhớ RAM.

---

## 4. Ứng Dụng Mẫu, CI/CD & Bash Automation

### 4.1. Sample App, PostgreSQL & Web Dashboard
- **Backend ([app/main.py](app/main.py)):** FastAPI (`fastapi==0.110.0`) chạy với Uvicorn 2 workers, kết nối PostgreSQL 16 cung cấp `/health`, CRUD `/api/v1/items`, `/api/v1/devops/system-stats` và `/api/v1/devops/trigger-backup`. Đóng gói Multi-stage Dockerfile ([app/Dockerfile](app/Dockerfile)) với non-root user `appuser` (UID `10001`).
- **Web Dashboard ([frontend/index.html](frontend/index.html)):** Giao diện trực quan hiển thị trạng thái 4 containers, badge node Active (`BLUE` / `GREEN`), form thao tác CRUD PostgreSQL và các nút demo Stress Test (Rate Limit 429), Trigger Backup, Health Probe.
- **Unit Tests ([app/tests/test_main.py](app/tests/test_main.py)):** 4 test cases bằng `pytest` kiểm tra `/`, `/health`, `system-stats` và `/api/v1/items`.

### 4.2. Pipeline CI/CD 2 Giai Đoạn
Thiết lập qua [.gitea/workflows/deploy.yaml](.gitea/workflows/deploy.yaml) và [.github/workflows/deploy.yaml](.github/workflows/deploy.yaml):
1. **Stage 1 — Lint & Unit Testing:** Chạy `flake8` kiểm tra PEP8/syntax và `pytest` cho bộ unit tests.
2. **Stage 2 — Blue-Green Zero-Downtime Deploy:** Build image gắn tag commit SHA và gọi `./scripts/blue_green_deploy.sh` tự động chuyển mạch, kiểm tra HTTP 200 qua cổng Nginx và gửi báo cáo Telegram Bot.

### 4.3. Bộ 6 Tập Lệnh Bash Quản Trị Hệ Thống Linux

| Script | Vai trò & Cơ chế Linux áp dụng |
| :--- | :--- |
| [scripts/setup_server.sh](scripts/setup_server.sh) | Bootstrap Ubuntu Server: cài `ufw`, `fail2ban`, Docker CE; cấu hình firewall UFW (`22, 80, 443`); cài crontab backup `02:00`; tối ưu kernel tại `/etc/sysctl.d/99-devops.conf` (`somaxconn=65535`, `tcp_tw_reuse=1`, `fs.file-max=2097152`). |
| [scripts/service_manager.sh](scripts/service_manager.sh) | CLI quản trị runtime (Menu 9 mục hoặc cờ lệnh): giám sát tài nguyên trực tiếp qua `docker stats` & `ss -tulpn`, `start`, `stop`, `set-port`, `switch-env`, `reload` (`nginx -t` + `SIGHUP`), `deploy-bg`, `logs`. |
| [scripts/blue_green_deploy.sh](scripts/blue_green_deploy.sh) | Điều phối Blue-Green HA: probe 5 lần, ghi `00-upstream.conf`, reload Nginx qua `SIGHUP`, drain 5s, tắt node cũ, thông báo Telegram. |
| [scripts/auto_backup.sh](scripts/auto_backup.sh) | Chạy qua `cron`: `docker exec devops_postgres pg_dump \| gzip -9`, phân quyền chặt `chmod 700/600`, tạo `sha256sum`, xóa bản cũ > 7 ngày (`find -mtime +7 -delete`), gửi báo cáo Telegram. |
| [scripts/benchmark_stress.sh](scripts/benchmark_stress.sh) | Gửi 120 requests (concurrency 20) qua `ab` hoặc `curl` song song để demo Rate Limiting `HTTP 429` của Nginx ngay trên terminal. |
| [scripts/generate_ssl.sh](scripts/generate_ssl.sh) | Sinh cặp khóa RSA 2048-bit & chứng chỉ X.509 self-signed bằng `openssl` (`chmod 600` cho private key). |

---

## 5. Phân Công Nhiệm Vụ Nhóm 3 Thành Viên

| Thành viên | Phụ trách chính | Công việc cụ thể |
| :--- | :--- | :--- |
| **Thành viên 1** | **Cấu hình Lõi Nginx, Bảo mật & Hardening OS** | Tối ưu `nginx/nginx.conf` (`epoll`, `gzip`, JSON log), bảo mật OWASP headers & Rate Limiting (`HTTP 429`) trong `app.conf`, SSL OpenSSL (`generate_ssl.sh`), hardening Ubuntu (`setup_server.sh`). |
| **Thành viên 2** | **Blue-Green HA & Bash Automation** | Thiết kế `docker-compose.yml` (4 containers, Cgroups, Networks), dynamic upstream `00-upstream.conf`, viết script `blue_green_deploy.sh` (probe + `SIGHUP` reload + drain) và menu CLI `service_manager.sh`. |
| **Thành viên 3** | **Sample App, Database Backup & CI Pipeline** | Quản lý Sample App & Web UI (`app/main.py`, `frontend/index.html`), `pytest`, script `benchmark_stress.sh`, tự động sao lưu PostgreSQL (`auto_backup.sh` qua `cron`) và pipeline CI/CD. |
