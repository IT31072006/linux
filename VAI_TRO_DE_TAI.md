# Vai Trò & Mục Tiêu Kỹ Thuật Của Đề Tài
## Đề Tài: "Configure and Deploy DevOps Services in Linux"
**Học phần:** Linux & Phần Mềm Nguồn Mở  
**Hệ điều hành mục tiêu:** Ubuntu Server 22.04 / 24.04 LTS  

---

## 1. Đặt Vấn Đề & Phạm Vi Trọng Tâm

Trong quá trình vận hành dịch vụ trên máy chủ Linux, bài toán sống còn nhất đối với kỹ sư hệ thống là làm sao để **cổng web chịu tải ổn định, chống tấn công quá tải và cập nhật phần mềm mới mà không làm gián đoạn người dùng (Zero-Downtime)**.

**Định hướng tinh gọn của đề tài:**  
Thay vì dàn trải nhiều công cụ gây loãng trọng tâm, nhóm tập trung thiết kế và làm chủ chuyên sâu **1 dịch vụ DevOps mã nguồn mở quan trọng nhất trên Linux — Nginx Web Gateway & High Availability**, kết hợp với bộ **Bash Scripts tự động hóa quản trị Linux**:

```mermaid
flowchart TD
    Core["DỊCH VỤ TRỌNG TÂM DUY NHẤT\nNginx Web Gateway & High Availability"]

    Core --> P1["1. Reverse Proxy & I/O Linux\nepoll O(1), sendfile, gzip,\nleast_conn & JSON access log"]
    Core --> P2["2. Gateway Security\nRate Limiting 15r/s (HTTP 429),\nOWASP Headers & SSL OpenSSL"]
    Core --> P3["3. Blue-Green Zero-Downtime\nDynamic Upstream + POSIX SIGHUP,\n5x Probe & Graceful Draining"]
    Core --> P4["4. Tự Động Hóa Linux (Bash)\nCgroups v2, Kernel sysctl, UFW,\nCLI Quản trị & Cron Backup DB"]
```

*(Ứng dụng FastAPI `app_blue`/`app_green` và cơ sở dữ liệu `PostgreSQL 16` đóng vai trò **Sample Application Target** để kiểm thử thực tế luồng Proxy, Blue-Green Switch và quy trình sao lưu định kỳ).*

---

## 2. Giá Trị Kỹ Thuật Cốt Lõi Của Đề Tài

### 2.1. Làm chủ Dịch vụ Nginx trên Linux ([nginx/nginx.conf](nginx/nginx.conf), [nginx/conf.d/app.conf](nginx/conf.d/app.conf))
- **Hiệu năng cấp Kernel:** Khai thác cơ chế **`use epoll`**, `worker_processes auto`, `worker_rlimit_nofile 65535`, `sendfile on`, `tcp_nopush on`, `tcp_nodelay on`.
- **Bảo vệ API & Gateway:** Cấu hình `limit_req_zone` trong RAM chia sẻ (`15 requests/s`, `burst=10 nodelay`), tự động phản hồi `HTTP 429 Too Many Requests`; cấu hình OWASP Security Headers và ẩn phiên bản (`server_tokens off`).
- **Hỗ trợ mã hóa HTTPS:** Tích hợp script [scripts/generate_ssl.sh](scripts/generate_ssl.sh) tạo cặp khóa RSA 2048-bit & chứng chỉ X.509 tự ký qua `openssl` (`chmod 600`).

### 2.2. High Availability với Blue-Green Deployment ([scripts/blue_green_deploy.sh](scripts/blue_green_deploy.sh))
- Luôn duy trì 2 container độc lập (`app_blue` :8001 và `app_green` :8002).
- Kiểm tra sức khỏe qua 5 lần HTTP Probe trước khi ghi đè tệp [nginx/conf.d/00-upstream.conf](nginx/conf.d/00-upstream.conf).
- Gửi tín hiệu **`POSIX SIGHUP`** (`nginx -s reload`) cho tiến trình Master của Nginx nạp cấu hình mới ngay trong RAM (**0ms downtime**), đợi 5 giây graceful draining rồi mới tắt container cũ.

### 2.3. Quản trị & Tự động hóa Hệ điều hành Linux
- **OS Hardening & Kernel Tuning ([scripts/setup_server.sh](scripts/setup_server.sh)):** Cấu hình `UFW` firewall, `fail2ban`, và tinh chỉnh tham số mạng nhân Linux tại `/etc/sysctl.d/99-devops.conf` (`somaxconn=65535`, `tcp_tw_reuse=1`, `fs.file-max=2097152`).
- **CLI Quản trị Runtime ([scripts/service_manager.sh](scripts/service_manager.sh)):** Giám sát tài nguyên Cgroups (`docker stats`) và socket (`ss -tulpn`), đổi port động, chuyển môi trường Staging/Production và kích hoạt Blue-Green.
- **Sao lưu PostgreSQL định kỳ ([scripts/auto_backup.sh](scripts/auto_backup.sh)):** Lập lịch tự động qua `crontab` lúc `02:00` sáng: `pg_dump | gzip -9`, băm `sha256sum`, phân quyền bảo mật `chmod 700/600`, tự xóa bản sao lưu quá 7 ngày và thông báo qua Telegram Bot.

---

## 3. Bảng Ánh Xạ Bài Toán Thực Tế & Giải Pháp Linux

| Bài toán vận hành trên Linux | Giải pháp kỹ thuật được triển khai | Thành phần phụ trách |
| :--- | :--- | :--- |
| Cập nhật phần mềm không downtime | Blue-Green Deployment, Nginx dynamic upstream, tín hiệu `POSIX SIGHUP` | [scripts/blue_green_deploy.sh](scripts/blue_green_deploy.sh), [00-upstream.conf](nginx/conf.d/00-upstream.conf) |
| Chống quá tải / DoS ở tầng Web | Nginx `epoll` + Rate Limiting (`15r/s`, `HTTP 429`) | [nginx/nginx.conf](nginx/nginx.conf), [nginx/conf.d/app.conf](nginx/conf.d/app.conf) |
| Kiểm soát tài nguyên & cô lập DB | Docker Cgroups v2 limits + Bridge network `internal: true` | [docker-compose.yml](docker-compose.yml) |
| Sao lưu dữ liệu & toàn vẹn file | `Cronjob` + `pg_dump \| gzip -9` + `sha256sum` + `chmod 700/600` | [scripts/auto_backup.sh](scripts/auto_backup.sh) |
| Giám sát tiến trình & port trên Linux | `docker stats` + `ss -tulpn` tích hợp trong CLI quản trị | [scripts/service_manager.sh](scripts/service_manager.sh) |
| Tối ưu tham số mạng nhân Linux | Kernel `sysctl` tuning + `UFW` firewall | [scripts/setup_server.sh](scripts/setup_server.sh) |
