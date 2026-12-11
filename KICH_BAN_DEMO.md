# KỊCH BẢN TỪNG BƯỚC CHI TIẾT DEMO ĐỒ ÁN CHO THẦY CÔ
## Đề Tài: "Configure and Deploy DevOps Services in Linux"
**Học phần:** Linux & Phần Mềm Nguồn Mở  
**Hệ điều hành thực nghiệm:** Ubuntu Server 22.04 / 24.04 LTS  
**Trọng tâm trình bày:** **1 Dịch vụ Cốt lõi duy nhất: Nginx Web Gateway & Blue-Green HA** *(cùng Sample App + PostgreSQL và Bash Automation Scripts)*  
**Thời lượng demo khuyến nghị:** 5 phút

---

## 0. BƯỚC CHUẨN BỊ TRƯỚC GIỜ G (CHECKLIST 1 PHÚT)

Trước khi đến lượt nhóm lên trình bày, hãy mở sẵn:

### 1. Chuẩn bị 2 Tab trình duyệt trên máy:
- **Tab 1 - Web Dashboard chính (qua Nginx):** [http://localhost:8088/](http://localhost:8088/) *(hoặc `http://localhost/` tùy biến `HOST_HTTP_PORT`)*
- **Tab 2 - Swagger API Docs (qua Nginx):** [http://localhost:8088/docs](http://localhost:8088/docs)

### 2. Chuẩn bị 1 cửa sổ Terminal tại thư mục dự án:
```bash
cd "/home/quan/Nam 3/linux va phan mem mo nguon/DoAnCuoiKi"
```

---

## KỊCH BẢN TRÌNH DIỄN 5 MÀN GỌN NHẸ & SẮC BÉN

```mermaid
flowchart LR
    M1["Màn 1: Trạng Thái 4 Containers\n& Giám sát tài nguyên Linux"] --> M2["Màn 2: Sample App & PostgreSQL"]
    M2 --> M3["Màn 3: Nginx Blue-Green\nZero-Downtime (SIGHUP)"]
    M3 --> M4["Màn 4: Nginx Rate Limiting\n(Chống DoS HTTP 429)"]
    M4 --> M5["Màn 5: Cronjob Auto Backup\n& SHA-256 Hash"]
```

---

### MÀN 1: TỔNG QUAN HỆ THỐNG GỌN NHẸ (4 CONTAINERS) & LINUX CLI
**Mục tiêu:** Chứng minh nhóm tập trung sâu vào **1 dịch vụ Nginx** cùng ứng dụng mẫu, kiểm soát tài nguyên trực tiếp bằng công cụ Linux (`docker stats`, `ss -tulpn`).

1. **Thao tác Terminal:**
   ```bash
   ./scripts/service_manager.sh status
   ```

2. **Lời thoại thuyết minh cho thầy nghe:**
   > *"Thưa thầy, tiếp thu góp ý của thầy về việc thu gọn phạm vi để đi sâu bản chất, nhóm em đã tinh gọn toàn bộ hệ thống xuống chỉ còn **4 containers**, tập trung chuyên sâu vào **1 dịch vụ DevOps cốt lõi là Nginx Web Gateway**:*
   > - *`devops_nginx`: Đảm nhận Reverse Proxy, Rate Limiting chống quá tải và chuyển mạch Blue-Green không gián đoạn.*
   > - *`devops_app_blue`, `devops_app_green` và `devops_postgres`: Là ứng dụng mẫu và cơ sở dữ liệu dùng để kiểm chứng Nginx và bài toán sao lưu tự động.*
   > - *Toàn bộ thông số CPU, RAM và port socket được nhóm kiểm soát trực tiếp qua CLI Linux (`docker stats` và `ss -tulpn`) và giới hạn trần tài nguyên bằng **Linux Cgroups v2**."*

---

### MÀN 2: KIỂM THỬ NGINX REVERSE PROXY & POSTGRESQL
**Mục tiêu:** Chứng minh Nginx định tuyến chuẩn xác request tĩnh (Frontend) và request động `/api/` vào Backend và lưu bền vững vào PostgreSQL.

1. **Thao tác trên Trình duyệt:**
   - Mở **Tab 1** ([http://localhost:8088/](http://localhost:8088/)).
   - Tại tab **"1. Dữ Liệu & Dịch Vụ"**, nhập một bản ghi mới:
     - **Tên tác vụ:** `Tối ưu Linux Kernel Buffer`
     - **Mô tả:** `Cấu hình somaxconn 65535 và tcp_tw_reuse cho Nginx Proxy`
     - Nhấn nút **"Lưu Vào Database"**. Bản ghi mới xuất hiện tức thì trên bảng.

2. **Kiểm tra nhanh dữ liệu thật trong PostgreSQL (tùy chọn):**
   ```bash
   PGPASSWORD=devops_secure_pass_2026 psql -h 127.0.0.1 -p 5433 -U postgres -d devops_db -c "SELECT id, name, created_at FROM items ORDER BY id DESC LIMIT 3;"
   ```

---

### MÀN 3: ĐIỂM SÁNG CHÍNH — NGINX BLUE-GREEN ZERO-DOWNTIME DEPLOYMENT
**Mục tiêu:** Trình diễn kỹ thuật nâng cấp phiên bản ứng dụng mà **không làm rớt kết nối người dùng (`0ms downtime`)** nhờ tín hiệu `POSIX SIGHUP`.

1. **Quan sát trước khi chạy:**
   - Trên Web Dashboard, chỉ cho thầy badge góc trên: **`BLUE NODE ACTIVE`** (hoặc `GREEN NODE ACTIVE`).

2. **Thao tác Terminal:**
   ```bash
   ./scripts/blue_green_deploy.sh 1.0.3
   ```

3. **Lời thoại thuyết minh từng bước cho thầy thấy:**
   > - *"Hiện tại node **BLUE** đang phục vụ khách. Script bắt đầu khởi chạy node **GREEN** ở cổng nội bộ `8002`."*
   > - *(Khi terminal chạy `Probe [1/5]`...)*: *"Hệ thống thực hiện **5 lần Healthcheck Probe** tới `/health`. Chỉ khi node mới phản hồi HTTP 200 OK, quá trình chuyển mạch mới diễn ra; nếu lỗi thì hủy bỏ ngay để giữ an toàn tuyệt đối cho node cũ."*
   > - *(Khi terminal chạy `nginx -s reload`)*: *"Script ghi lại file `00-upstream.conf` và gửi tín hiệu **`POSIX SIGHUP`** tới Nginx Master Process. Nginx sinh Worker mới đón khách mới và giữ Worker cũ phục vụ nốt các request dang dở $\rightarrow$ **0ms gián đoạn**."*
   > - *(Khi terminal chạy `Graceful Draining 5s`)*: *"Đợi 5 giây hoàn tất kết nối cũ rồi tắt node cũ để giải phóng RAM cho Linux."*

4. **Xác nhận kết quả:**
   - Quay lại Web Dashboard, nhấn **F5**: Badge đổi sang **`GREEN NODE ACTIVE`** (hoặc ngược lại).

---

### MÀN 4: BẢO MẬT TẦNG GATEWAY — NGINX RATE LIMITING (HTTP 429)
**Mục tiêu:** Chứng minh Nginx tự bảo vệ trước tấn công DoS / lạm dụng API bằng module `limit_req_zone`.

1. **Thao tác Terminal:**
   ```bash
   ./scripts/benchmark_stress.sh
   ```
   *(Hoặc bấm nút **"Chạy Stress Test (40 Requests)"** ngay trên Tab 2 của Web Dashboard).*

2. **Chỉ điểm nhấn cho thầy xem:**
   - **Trên Terminal / Web UI:** Nginx cho qua các request đầu (`HTTP 200 OK`), sau đó chặn ngay các request vượt ngưỡng 15 req/s bằng **`HTTP 429 Too Many Requests`**.
   - Xem log JSON của Nginx ghi nhận sự kiện chặn 429:
     ```bash
     docker compose logs --tail=20 nginx | grep '429'
     ```

---

### MÀN 5: TỰ ĐỘNG HÓA LINUX — AUTO BACKUP POSTGRESQL & SHA-256
**Mục tiêu:** Chứng minh kỹ năng quản trị Linux (Cronjob, piping nén luồng, phân quyền chặt chẽ `chmod 700/600`, kiểm tra toàn vẹn).

1. **Thao tác Terminal:**
   ```bash
   ./scripts/auto_backup.sh && ls -la backups/
   ```

2. **Chỉ các điểm kỹ thuật Linux cho thầy:**
   - Thư mục `backups/` phân quyền **`drwx------` (`chmod 700`)**.
   - Tệp `.sql.gz` phân quyền **`-rw-------` (`chmod 600`)**.
   - Tệp `.sha256` xác thực tính toàn vẹn dữ liệu.
   - Cơ chế dọn dẹp tự động bản backup cũ hơn 7 ngày (`find -mtime +7 -delete`) chạy lúc `02:00` sáng hàng ngày qua `crontab`.

---

## 3. CHEAT-SHEET ỨNG BIẾN KHI THẦY CÔ ĐẶT CÂU HỎI

| Câu hỏi của Thầy | Cách trả lời "ăn điểm" |
| :--- | :--- |
| **Q1: Tại sao nhóm chọn tập trung duy nhất vào Nginx?** | *"Dạ thưa thầy, Nginx là dịch vụ Gateway quan trọng nhất của máy chủ web Linux. Tập trung vào Nginx giúp nhóm em đi sâu cấu hình thực chiến: `epoll` I/O, Rate Limiting chống DoS, SSL OpenSSL và đặc biệt là chuyển mạch Blue-Green Zero-Downtime bằng tín hiệu nhân `SIGHUP`."* |
| **Q2: Nginx reload bằng cách nào mà không rớt kết nối?** | *"Dạ thưa thầy, Nginx dùng kiến trúc Master–Worker. Khi gửi tín hiệu `POSIX SIGHUP` (`nginx -s reload`), Master kiểm tra cú pháp, tạo Worker mới đón kết nối mới, trong khi Worker cũ tiếp tục phục vụ xong các kết nối đang mở rồi mới tự kết thúc."* |
| **Q3: Tại sao Nginx chịu tải cao hơn web server truyền thống?** | *"Dạ thưa thầy, Nginx chạy bất đồng bộ hướng sự kiện dùng system call **`epoll`** của Linux Kernel (độ phức tạp $\mathcal{O}(1)$), thay vì tạo tiến trình/thread riêng cho từng kết nối như mô hình truyền thống."* |
| **Q4: Làm sao bảo vệ Database và tránh quá tải RAM trên máy ảo?** | *"Dạ thưa thầy, PostgreSQL được cô lập trong mạng nội bộ `backend_net` (`internal: true`), và mỗi container đều có `deploy.resources.limits` giao tiếp với **Linux Cgroups v2** để giới hạn trần CPU/RAM."* |
