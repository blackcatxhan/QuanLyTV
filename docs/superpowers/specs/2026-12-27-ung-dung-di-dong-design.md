# Quản lý TV cho Android, iPhone và iPad: thiết kế

Trạng thái: đã duyệt ngày 27/12/2026 (phong cách Satin Chassis, Flutter).

## Mục đích

Điều khiển và quản lý Android TV trong mạng nhà từ điện thoại và máy tính bảng, ngang chức năng với
`QuanLyTV.exe`. GitHub Actions build được iOS, Android, Windows và macOS.

## Mục tiêu

- Đủ 7 trang của bản Windows: Tổng quan, Điều khiển, Ứng dụng, Tệp trên TV, Màn hình, Tùy biến, Công cụ.
- Giữ nguyên luật bảo vệ của `src/remote.py`, `src/tvops.py`, `src/extras.py`: cùng điều kiện từ chối, mọi
  chữ người dùng gõ đều được trích dẫn trước khi tới shell của TV.
- iPad dùng bố cục hai cột, không phải bản điện thoại phóng to.
- Giao diện tiếng Việt, có bản sáng và tối theo hệ thống.

## Không làm

- Không sửa bản Python; nó vẫn là bản Windows đang dùng.
- Không hỗ trợ gỡ lỗi không dây kiểu ghép mã (TLS); chỉ cổng 5555 như bản cũ.
- Không phát hành lên cửa hàng, không có máy chủ, không thu thập dữ liệu.
- Bản Flutter trên máy tính không có kéo thả tệp.

## Các cách đã cân nhắc

| Cách | Đánh đổi |
|---|---|
| **Flutter (đã chọn)** | Một mã nguồn cho 4 nền tảng, có socket TCP sẵn; phải viết lại lõi ADB bằng Dart. |
| React Native / Expo | Cần module riêng cho TCP, Windows và macOS là bản ngoài luồng chính. |
| Tauri 2 | Dùng lại được HTML cũ, nhưng giao diện cũ làm cho chuột và phần di động còn mỏng. |

## Khác bản Windows

- **Lưu tệp:** ảnh và video vào Ảnh; APK và tệp tải về mở bảng chia sẻ. Trên máy tính lưu vào `Downloads/QuanLyTV`.
- **Hẹn giờ ngủ chạy trên TV**, vì iOS tạm dừng ứng dụng chạy nền. Vòng lặp trên TV so giờ thật; nếu TV đã ngủ
  từ trước và chỉ thức lại sau giờ hẹn hơn 2 phút thì bỏ qua, không làm TV tắt bất ngờ.
- **Kết nối lại khi mở lại ứng dụng**, vì hệ điều hành cắt socket khi ứng dụng xuống nền.
- **Nhiều luồng ADB cùng lúc**, để bấm phím không phải chờ ảnh chụp màn hình.
- Khóa ADB nằm trong thư mục riêng của ứng dụng, không sao lưu lên đám mây.

## Giao diện

`app/DESIGN.md` là thẻ Satin Chassis của Stringers, kèm phần điều chỉnh cho dự án. Mỗi màn hình có đúng một ô kính
đen: đó là TV. Dưới kính là các núm chuyển mục. Vòng kim loại là phím hướng. Đèn đỏ nghĩa là đang kết nối.

```
Điện thoại                     iPad (từ 720 điểm)
+------------------+           +---------------+------------------+
| [ kính: TV    ●] |           | [ kính: TV ●] |  nội dung mục    |
|  o   o   o    o  |           |  o  o  o   o  |  (Điều khiển,    |
|   (  vòng   )    |           |  phím nhanh   |   Ứng dụng...)   |
|   (  hướng  )    |           |  RAM, bộ nhớ  |                  |
| [phím][phím][..] |           |               |                  |
+------------------+           +---------------+------------------+
```

Bốn mục: Điều khiển, Màn hình, Ứng dụng, Thêm (Tổng quan, Tệp, Tùy biến, Công cụ).

## Build

`QuanLyTV` là gốc của một kho riêng, vì kho `cleanyourtv` không nhận bản chuyển nền tảng hay workflow phát hành.
Workflow chạy phân tích và kiểm thử trước, rồi build song song. Không có bí mật thì Android ký bằng khóa thử và iOS
ra `.ipa` chưa ký; có bí mật thì ký thật. Đẩy thẻ `v*` thì tạo bản phát hành nháp.

## Để người xây quyết định

Tên lớp, cách chia tệp, hoạt ảnh, và chi tiết trạng thái trống.
