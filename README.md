# Quản lý TV

Điều khiển và quản lý Android TV trong mạng nhà, từ điện thoại, máy tính bảng hoặc máy tính: điều khiển từ xa, xem và
chụp màn hình TV, cài và gỡ ứng dụng, chép tệp, đổi giao diện TV Home, hẹn giờ ngủ, DNS chặn quảng cáo.

| Thư mục | Nội dung |
| --- | --- |
| [`app/`](app/) | Ứng dụng Flutter cho Android, iPhone, iPad, macOS và Windows. Xem [hướng dẫn](HUONG_DAN_DI_DONG.md). |
| [`src/`](src/) | Bản Windows viết bằng Python, build bằng `build.bat`. Xem [hướng dẫn](HUONG_DAN.md). |
| [`themes/`](themes/) | Các giao diện cho màn hình chính TV Home. |

Tệp cài đặt do workflow **Build** tạo ra: mở tab Actions, chọn lần chạy mới nhất, xem mục Artifacts.

TV phải bật gỡ lỗi qua mạng. Kết nối này không được mã hóa: chỉ dùng trong mạng nhà, và tắt đi khi không cần nữa.

Dùng giao diện và một phần công cụ của [cleanyourtv](https://github.com/Gathin23/cleanyourtv) theo giấy phép MIT,
xem [`NOTICE`](NOTICE).
