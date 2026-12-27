# Quản lý TV: hướng dẫn build và sử dụng

Công cụ Windows điều khiển Android TV qua ADB trong mạng nhà. Thư mục này tự đủ: chép nguyên thư mục
`QuanLyTV` sang máy khác là build được.

## Build file .exe

Cần: Windows 10/11, [Python 3.10 trở lên](https://www.python.org/downloads/) (khi cài, chọn **Add to PATH**),
và mạng Internet cho lần build đầu.

1. Nhấp đúp **`build.bat`**.
2. Chờ 4 bước: tạo `.venv`, cài thư viện, chạy kiểm thử, đóng gói.
3. Kết quả nằm ở **`dist\QuanLyTV.exe`**. File này chạy được trên máy không cài Python.

Muốn build lại từ đầu: xóa `.venv`, `build`, `dist` rồi chạy lại `build.bat`.

| Lỗi | Cách xử lý |
|---|---|
| "Can Python 3.10" | Cài Python và chọn Add to PATH, mở lại cửa sổ. |
| Lỗi ở bước 2 | Kiểm tra mạng hoặc proxy. |
| Lỗi ở bước 4 | Đóng `QuanLyTV.exe` đang chạy. Nếu phần mềm diệt virus chặn file vừa tạo, thêm ngoại lệ cho thư mục `dist`. |

## Chuẩn bị TV

1. Cài đặt > Giới thiệu: bấm **Bản dựng** 7 lần để hiện tùy chọn nhà phát triển.
2. Tùy chọn cho nhà phát triển: bật **Gỡ lỗi qua mạng** (hoặc Gỡ lỗi USB, tùy TV).
3. Mở công cụ, bấm **Tìm TV**, chọn địa chỉ, rồi bấm **Cho phép** trên TV.

Máy tính và TV phải cùng mạng. Kết nối cổng 5555 **không mã hóa**: dùng xong nên tắt gỡ lỗi trên TV.

## Chức năng

| Trang | Làm được |
|---|---|
| Tổng quan | Xem màn hình TV trực tiếp, bộ nhớ, biểu đồ RAM, thời gian bật; về Home, đánh thức, cho ngủ, dọn RAM |
| Điều khiển | Remote đầy đủ (cả bàn phím máy tính), gõ chữ không dấu lên TV, mở liên kết |
| Ứng dụng | Mở, buộc dừng, sao lưu APK, tắt và bật lại, xóa dữ liệu, gỡ |
| Tệp trên TV | Duyệt `/sdcard`, chép lên, tải về, tạo thư mục, xóa |
| Màn hình | Chụp, xem trực tiếp, quay video 10 đến 60 giây |
| Công cụ | Mở trang cài đặt trên TV, khởi động lại, xem nhật ký lỗi |
| Tùy biến | Âm lượng, thời gian chờ màn hình, hẹn giờ ngủ, DNS chặn quảng cáo, dock và theme của TV Home |

Tên, icon, phiên bản ứng dụng được đọc bằng một chương trình nhỏ (`info.dex`) chạy trên TV; nó nằm ở
`/data/local/tmp`, không cài gì. Trang Ứng dụng còn xem được dung lượng và RAM. TV đổi địa chỉ IP thì công
cụ tự tìm lại theo số sê-ri. **Cài từ link** tải tệp `.apk` về máy rồi cài. Trang Màn hình cho phép bấm
hoặc kéo trên ảnh để điều khiển (ứng dụng chỉ nhận phím điều hướng sẽ không phản hồi).

Nút **Cài APK**, hoặc kéo thả nhiều tệp `.apk` vào cửa sổ, sẽ cài lần lượt từng tệp.
Ảnh, video, tệp tải về và APK sao lưu nằm ở `Downloads\QuanLyTV`.

## Giới hạn

- Gỡ, tắt và xóa dữ liệu chỉ áp dụng cho ứng dụng bạn tự cài. Gói hệ thống, launcher và màn hình chính
  được bảo vệ. Trang "Đang tắt" cho phép bật lại gói đã tắt trước đó.
- TV hình, HDMI và một số ứng dụng phim chặn chụp và quay màn hình. Quay màn hình không có tiếng.
- Đổi theme hoặc dock sẽ khởi động lại TV Home; nếu bạn đã tự xếp ứng dụng trên TV thì dock có thể hiện
  khác (số ô dock theo số cột của launcher).
- Hẹn giờ ngủ chạy trên máy tính: đóng cửa sổ là hủy.
- Xem trực tiếp là ảnh chụp liên tiếp, không phải video mượt, và làm TV bận thêm một chút.

## Cấu trúc thư mục

```
QuanLyTV/
  build.bat          build tự động
  requirements.txt   thư viện và phiên bản
  src/app.py         chương trình chính (máy chủ cục bộ và cửa sổ)
  src/tvops.py       các thao tác trên TV
  src/extras.py      tên và icon ứng dụng, cài đặt TV, theme, dock, tải từ link
  src/helper/        Info.java và bản đã biên dịch info.dex
  themes/            theme được đóng gói cùng .exe
  src/remote.py      luật bảo vệ, tìm TV; cũng chạy được bằng dòng lệnh
  src/device.py      kết nối ADB
  src/ui/            giao diện
  tests/             kiểm thử
```

Chạy từ mã nguồn (sau khi đã build một lần): `.venv\Scripts\python src\app.py`.
Khóa ADB được lưu ở `%USERPROFILE%\.cleanyourtv\`, không nằm trong thư mục này; đừng chia sẻ nó.

`info.dex` đã được biên dịch sẵn nên build không cần JDK. Nếu sửa `Info.java`: biên dịch bằng `javac`
(`-source 8 -target 8 -bootclasspath android.jar`), rồi `d8 --min-api 26`, đổi tên `classes.dex` thành `info.dex`.
