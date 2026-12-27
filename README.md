<div align="center">

# Quản lý TV

**Biến điện thoại, máy tính bảng hoặc máy tính thành trung tâm điều khiển Android TV.**

Nối thẳng tới TV trong mạng nhà. Không quảng cáo, không tài khoản, không cần cài thêm ứng dụng nào lên TV.

[![Build](https://github.com/blackcatxhan/QuanLyTV/actions/workflows/build.yml/badge.svg)](https://github.com/blackcatxhan/QuanLyTV/actions/workflows/build.yml)

<img src="docs/images/gioi-thieu.webp" width="820" alt="Ứng dụng trên iPhone, iPad và điện thoại Android">

[Android](#android) · [iPhone](#iphone) · [iPad](#ipad) · [macOS](#macos) · [Windows](#windows) · [Khi gặp lỗi](#khi-gặp-lỗi)

</div>

## Làm được gì

<img src="docs/images/chuc-nang.webp" alt="Bốn mục chính: Điều khiển, Màn hình, Ứng dụng, Tùy biến">

| Mục | Chức năng |
| --- | --- |
| **Điều khiển** | Phím hướng, âm lượng, nguồn, kênh, phím số, phát nhạc và phim; gõ chữ và mở liên kết trên TV |
| **Màn hình** | Xem hình TV trên thiết bị, chạm lên hình để điều khiển, chụp ảnh, quay video 10 đến 60 giây |
| **Ứng dụng** | Cài APK từ tệp hoặc liên kết, mở, buộc dừng, sao lưu, tắt, xóa dữ liệu, gỡ |
| **Thêm** | Tối ưu TV (tắt quảng cáo và gói thừa theo mẫu TV, hoàn tác được), bộ nhớ và RAM, chép tệp hai chiều, hẹn giờ ngủ, DNS chặn quảng cáo, 35 giao diện TV Home, khởi động lại TV |

Ứng dụng hệ thống và màn hình chính của TV được bảo vệ: từ đây không tắt hay gỡ nhầm được.

## Bước 1: chuẩn bị TV

Chỉ làm một lần, và dùng chung cho mọi thiết bị.

<img src="docs/images/chuan-bi-tv.webp" alt="Ba bước trên TV: bấm Bản dựng 7 lần, bật Gỡ lỗi qua mạng, chọn Cho phép">

1. Trên TV, mở **Cài đặt**, **Giới thiệu** (có TV để trong mục Hệ thống). Chọn dòng **Bản dựng** và bấm OK 7 lần.
2. Quay lại, mở **Tùy chọn cho nhà phát triển**, bật **Gỡ lỗi qua mạng**. TV không có mục này thì bật **Gỡ lỗi qua USB**.
3. Khung **Cho phép** chỉ hiện ở lần kết nối đầu tiên, sau khi bạn làm xong bước 3 bên dưới.

> [!IMPORTANT]
> Kết nối gỡ lỗi không được mã hóa. Chỉ dùng trong mạng nhà, và tắt gỡ lỗi trên TV khi không cần nữa.

## Bước 2: cài ứng dụng

**Tải tệp cài đặt.** Vào [Releases](https://github.com/blackcatxhan/QuanLyTV/releases) và chọn tệp cho thiết bị của bạn.
Nếu ở đó chưa có gì, lấy bản build mới nhất:

1. Đăng nhập GitHub, mở [danh sách build](https://github.com/blackcatxhan/QuanLyTV/actions/workflows/build.yml).
2. Chọn dòng trên cùng có dấu tích xanh, kéo xuống mục **Artifacts**, bấm tên nền tảng.
3. GitHub gói thêm một lớp `.zip`: giải nén ra rồi mới dùng tệp bên trong.

| Thiết bị | Cần phiên bản | Tệp |
| --- | --- | --- |
| Điện thoại, máy tính bảng Android | Android 7.0 trở lên | `QuanLyTV-android.apk` |
| iPhone, iPad | iOS, iPadOS 15 trở lên | `QuanLyTV-ios-chua-ky.ipa` |
| Máy Mac (chip Apple và Intel) | macOS 12 trở lên | `QuanLyTV-macos.zip` |
| Máy tính Windows 64 bit | Windows 10 trở lên | `QuanLyTV-windows.zip` |

### Android

<img src="docs/images/android.webp" width="640" alt="Ứng dụng trên điện thoại Android: điều khiển, cài APK lên TV, tệp trên TV">

1. Mở `QuanLyTV-android.apk` trên điện thoại.
2. Android hỏi về nguồn cài đặt: chọn **Cài đặt**, bật **Cho phép từ nguồn này**, quay lại và bấm **Cài đặt**.
3. Nếu Play Protect cảnh báo ứng dụng lạ, mở phần chi tiết rồi chọn **Vẫn cài đặt**.

**Tệp lưu ở đâu:** ảnh và video vào ứng dụng Ảnh; tệp tải về và APK sao lưu vào `Download/QuanLyTV`.

**Đang dùng bản 1.1.0 trở về trước:** các bản đó mang chữ ký tạm, nên phải gỡ một lần rồi mới cài được bản mới. Nếu đã dùng
Tối ưu TV, hãy bấm **Hoàn tác** trước khi gỡ. Sau đó TV sẽ hỏi Cho phép lại một lần. Từ bản sau, ứng dụng tự cập nhật được.

### iPhone

<img src="docs/images/iphone.webp" width="640" alt="Ứng dụng trên iPhone: điều khiển, chụp và quay màn hình, đổi giao diện TV">

Tệp `.ipa` chưa có chữ ký của Apple, nên bạn cần một máy tính để ký bằng Apple ID của mình.

1. Trên máy tính Windows hoặc Mac, cài [Sideloadly](https://sideloadly.io). Trên Windows cần thêm iTunes bản tải từ trang của
   Apple, không phải bản trong Microsoft Store.
2. Cắm iPhone vào máy tính bằng cáp, chọn **Tin cậy** trên iPhone.
3. Kéo `QuanLyTV-ios-chua-ky.ipa` vào Sideloadly, nhập Apple ID, bấm **Start**. Bạn nên dùng một Apple ID phụ, vì đây là phần mềm
   của bên thứ ba.
4. Trên iPhone: **Cài đặt**, **Cài đặt chung**, **VPN & Quản lý thiết bị**, chọn Apple ID của bạn, bấm **Tin cậy**.
5. **Cài đặt**, **Quyền riêng tư & Bảo mật**, **Chế độ nhà phát triển**, bật lên và khởi động lại máy (từ iOS 16).
6. Mở ứng dụng, bấm **Tìm TV**. Khi iPhone hỏi quyền **mạng cục bộ**, chọn **Cho phép**; thiếu quyền này ứng dụng không thấy TV.

**Tệp lưu ở đâu:** ảnh và video vào ứng dụng Ảnh; tệp tải về vào ứng dụng **Tệp**, mục Quản lý TV.

**Hạn dùng:** với Apple ID miễn phí, ứng dụng ngừng mở sau 7 ngày. Cắm cáp và cài lại bằng cùng Apple ID thì dữ liệu còn nguyên.
Tài khoản Apple Developer trả phí thì dùng được một năm.

### iPad

<img src="docs/images/ipad.webp" width="760" alt="Ứng dụng trên iPad ngang và dọc, chia hai cột">

Cài giống hệt [iPhone](#iphone), cùng một tệp `.ipa`. Khác ở cách dùng:

- iPad ngang chia hai cột: hình TV và các mục luôn ở bên trái, phần điều khiển ở bên phải. iPad dọc đặt hình TV ở trên.
- Có bàn phím rời thì ở mục Điều khiển, phím mũi tên di chuyển trên TV, **Enter** là OK, **Esc** hoặc **Backspace** là Quay lại,
  **Home** là Home.
- Khi chia đôi màn hình với ứng dụng khác mà cửa sổ hẹp, ứng dụng tự chuyển sang bố cục điện thoại.

### macOS

<img src="docs/images/macos.webp" width="640" alt="Ứng dụng trong cửa sổ macOS">

1. Giải nén `QuanLyTV-macos.zip`, kéo **QuanLyTV** vào thư mục **Ứng dụng**.
2. Mở ứng dụng. macOS chặn lại vì ứng dụng chưa được Apple xác minh; bấm **Xong**.
3. Mở **Cài đặt hệ thống**, **Quyền riêng tư & Bảo mật**, cuộn xuống phần Bảo mật, bấm **Vẫn mở** rồi nhập mật khẩu. Nút này chỉ hiện
   khoảng một giờ sau khi bạn thử mở ứng dụng.
4. Bấm **Tìm TV**. Từ macOS 15, máy hỏi quyền **mạng cục bộ**: chọn **Cho phép**.

**Tệp lưu ở đâu:** thư mục Tải về, mục `QuanLyTV`. **Bàn phím:** giống iPad.

### Windows

<img src="docs/images/windows.webp" width="640" alt="Ứng dụng trong cửa sổ Windows, bản tối">

1. Giải nén **toàn bộ** `QuanLyTV-windows.zip` vào một thư mục, đừng chạy ngay trong tệp nén.
2. Chạy `QuanLyTV.exe`. Nếu hiện **Windows đã bảo vệ PC của bạn**, bấm **Thông tin thêm** (More info), **Vẫn chạy** (Run anyway).

**Tệp lưu ở đâu:** thư mục Tải xuống, mục `QuanLyTV`. **Bàn phím:** giống iPad. **Gỡ:** xóa thư mục.

Kho này còn có một bản Windows khác viết bằng Python, gói trong một tệp `.exe`; xem [hướng dẫn riêng](HUONG_DAN.md).

## Bước 3: kết nối

<img src="docs/images/ket-noi.webp" width="640" alt="Ba bước kết nối: bấm Tìm TV, chọn TV, chọn Cho phép trên TV">

1. Nối thiết bị vào **cùng mạng Wi-Fi** với TV, mở ứng dụng, bấm **Tìm TV**.
2. Chọn TV vừa tìm thấy. Biết sẵn địa chỉ IP thì nhập thẳng vào ô bên dưới.
3. Nhìn lên TV, đánh dấu **Luôn cho phép**, chọn **Cho phép**.

Từ lần sau ứng dụng tự nối, kể cả khi TV đổi địa chỉ IP. Mỗi thiết bị có khóa riêng nên phải được TV cho phép một lần.

## Cập nhật

Phiên bản đang dùng nằm ở cuối mục **Thêm**, và ở màn hình đầu khi chưa kết nối TV. Bấm vào đó để kiểm tra bản mới. Mỗi ngày ứng
dụng cũng tự hỏi GitHub tối đa một lần khi mở (tắt được ở cùng chỗ); có bản mới thì nút **Thêm** sáng đèn đỏ.

| Thiết bị | Cách cập nhật |
| --- | --- |
| Windows | Bấm **Tải và cài**. Ứng dụng tự đóng, thay bản cũ rồi mở lại. |
| Android | Bấm **Tải và cài**, rồi bấm **Cập nhật** khi Android hỏi. Lần đầu cần bật **Cho phép từ nguồn này**. |
| macOS | Bấm **Tải bản mới**, giải nén tệp trong thư mục Tải về, kéo vào **Ứng dụng** và chọn **Thay thế**. |
| iPhone, iPad | Ứng dụng chỉ báo tin. Tải tệp `.ipa` mới và cài đè bằng Sideloadly với cùng Apple ID. |

Tệp tải về chỉ được cài khi mã SHA-256 khớp với mã GitHub ghi cho bản phát hành. Bản 1.1.0 trở về trước chưa có chức năng này nên cần
cài tay một lần.

## Khi gặp lỗi

| Hiện tượng | Cách xử lý |
| --- | --- |
| Không tìm thấy TV | Bật TV, kiểm tra cùng Wi-Fi (không dùng mạng khách), tắt VPN, rồi nhập tay địa chỉ IP xem trong cài đặt mạng của TV. |
| iPhone, iPad, Mac không thấy TV nào | Cài đặt, Quyền riêng tư & Bảo mật, **Mạng cục bộ**: bật Quản lý TV. |
| Chờ mãi ở "Hãy nhìn lên TV" | Trên TV: Tùy chọn cho nhà phát triển, **Thu hồi ủy quyền gỡ lỗi**, rồi kết nối lại. |
| Hình TV bị đen hoặc không có | Netflix, cổng HDMI và một số ứng dụng phim chặn chụp màn hình. Các phím điều khiển vẫn dùng được. |
| Gõ chữ mất dấu | TV chỉ nhận chữ không dấu khi gõ từ xa. |
| Không đổi được giao diện và dock | Cần cài màn hình chính [TV Home](https://github.com/Gathin23/cleanyourtv) trên TV. |
| TV mất mạng sau khi đổi DNS | Vào Thêm, Tùy biến, Private DNS, chọn **Tự động**. |
| Ứng dụng iPhone không mở nữa | Chữ ký 7 ngày đã hết hạn: cài lại bằng Sideloadly. |

Samsung (Tizen), LG (webOS) và Roku không phải Android TV nên không dùng được.

## Dành cho người phát triển

| Thư mục | Nội dung |
| --- | --- |
| [`app/`](app/) | Ứng dụng Flutter cho cả năm loại thiết bị |
| [`src/`](src/) | Bản Windows viết bằng Python, build bằng `build.bat` |
| [`themes/`](themes/) | Các giao diện TV Home |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | Kiểm tra và build bốn nền tảng |

Cách build trên GitHub, tạo bản phát hành và ký ứng dụng: [HUONG_DAN_DI_DONG.md](HUONG_DAN_DI_DONG.md).

Các ảnh trong trang này do chính ứng dụng vẽ ra với một TV giả; khung máy và menu của TV là hình minh họa, nên TV của bạn có thể
trông khác một chút.

## Bản quyền

Các giao diện và một phần công cụ lấy từ dự án [cleanyourtv](https://github.com/Gathin23/cleanyourtv), giấy phép MIT: xem
[`NOTICE`](NOTICE). Ảnh nền trong từng giao diện có thể có giấy phép riêng, ghi trong `CREDITS.md` của giao diện đó.
