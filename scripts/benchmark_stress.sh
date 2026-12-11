#!/usr/bin/env bash
# ==============================================================================
# Script: benchmark_stress.sh
# Mục đích: Giả lập lưu lượng tải cao phục vụ Live Demo cho giảng viên.
#           Kích hoạt và kiểm chứng cơ chế Rate Limiting (HTTP 429) của Nginx.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"

HTTP_PORT="80"
if [[ -f "$ENV_FILE" ]]; then
    HTTP_PORT=$(grep -E '^HOST_HTTP_PORT=' "$ENV_FILE" | cut -d '=' -f2 || echo "80")
fi

TARGET_URL="http://127.0.0.1:${HTTP_PORT}"
TOTAL_REQUESTS=120
CONCURRENCY=20

echo "=========================================================="
echo ">>> [STRESS TEST] Kiểm chứng Nginx Rate Limiting (15 req/s)..."
echo "    - Target: ${TARGET_URL}/api/v1/devops/system-stats"
echo "    - Tổng số requests: ${TOTAL_REQUESTS}"
echo "    - Mức độ đồng thời (Concurrency): ${CONCURRENCY}"
echo "=========================================================="

if command -v ab &>/dev/null; then
    echo "[+] Đang chạy Apache Benchmark (ab)..."
    ab -n "$TOTAL_REQUESTS" -c "$CONCURRENCY" "${TARGET_URL}/api/v1/devops/system-stats" || true
else
    echo "[+] Sử dụng curl đa luồng gửi ${TOTAL_REQUESTS} requests..."
    TMP_LOG=$(mktemp)
    trap 'rm -f "$TMP_LOG"' EXIT
    for i in $(seq 1 "$TOTAL_REQUESTS"); do
        curl -s -o /dev/null -w "%{http_code}\n" "${TARGET_URL}/api/v1/devops/system-stats" >> "$TMP_LOG" &
        if (( i % CONCURRENCY == 0 )); then
            wait
        fi
    done
    wait

    OK_COUNT=$(grep -c "^200$" "$TMP_LOG" || true)
    BLOCKED_COUNT=$(grep -c "^429$" "$TMP_LOG" || true)
    echo ""
    echo ">>> Thống kê phản hồi từ Nginx Gateway:"
    echo "    - HTTP 200 OK (Cho qua)                 : ${OK_COUNT}"
    echo "    - HTTP 429 Too Many Requests (Bị chặn)  : ${BLOCKED_COUNT}"
fi

echo ""
echo "=========================================================="
echo ">>> [KIỂM TRA LOG NGINX]:"
echo "    Xem 10 dòng request bị Nginx Rate Limiting chặn gần nhất:"
echo "    docker compose logs --tail=30 nginx | grep '429'"
echo "=========================================================="
