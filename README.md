# KZIsland

Tweak **Dynamic Island / Virtual Notch** mã nguồn mở (clean-room) viết bằng Theos, tối ưu cho **iPhone 7 • iOS 15.8.8 • Dopamine RootHide** (`arm64` + `arm64e`).

## Tính năng v1.0.0
- **Virtual Notch / Dynamic Island** chạy trên `SpringBoard` (cửa sổ `UIWindow` pass-through riêng, không chặn cảm ứng ngoài vùng đảo).
- **Chế độ nghỉ tối ưu cho iPhone 7:** Đen thuần, **Đồng hồ mini (`HH:mm`)**, hoặc **Tự ẩn** khi không có hoạt động.
- **Trình phát nhạc (Now Playing):** Ảnh bìa album, sóng âm visualizer động tự đồng bộ màu ảnh bìa, thẻ mở rộng có nút Trước / Phát-Tạm dừng / Tiếp theo và thanh tua thời gian thực (qua `MediaRemote`).
- **Volume HUD trên đảo:** Thay thế/ẩn thanh âm lượng mặc định của iOS 15.
- **Thông báo nhanh (Live Notices):** Cắm sạc / đầy pin, nguồn điện thấp, gạt chuông / im lặng, chế độ máy bay, đèn pin (chấm vàng chỉ báo), kết nối tai nghe / Bluetooth, ghi màn hình (chấm đỏ), cuộc gọi đang diễn ra, xem nhanh thông báo ứng dụng.
- **Cử chỉ & Taptic Engine:** Chạm 1 lần, chạm đúp, nhấn giữ (mặc định bật/tắt đèn pin), vuốt trái/phải chuyển bài, vuốt lên thu gọn/ẩn tạm.
- **Cài đặt tiếng Việt đầy đủ** (`Cài đặt → KZIsland`), áp dụng trực tiếp không cần Respring, có nút Respring và Đặt lại mặc định cho iPhone 7.

## Cài đặt
1. Tải file `.deb` mới nhất trong mục **Releases** của repo này.
2. Mở bằng **Sileo**, **Zebra** hoặc **Filza** trên máy chạy **Dopamine RootHide** (iOS 15+).
3. Respring và vào **Cài đặt → KZIsland** để tuỳ chỉnh.

## Build tự động
Repo này để chế độ **Public** nên GitHub Actions build miễn phí (không tốn phút private). Mỗi lần push lên `main` hoặc chạy thủ công trong tab **Actions**, workflow sẽ biên dịch bằng `roothide/theos` + `iPhoneOS16.5.sdk` với `THEOS_PACKAGE_SCHEME=roothide` và tự phát hành file `.deb` lên **Releases**.

## Build thủ công (nếu có Theos RootHide)
```bash
gmake package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```
