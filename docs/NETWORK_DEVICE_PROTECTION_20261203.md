# Astra 2.4 (44): bảo vệ kết nối và môi trường thiết bị

## Phạm vi

Build 44 bật hai cờ độc lập `networkProtectionEnforced` và
`deviceEnvironmentEnforced`. Server tiếp tục `auth_and_data`: license, HWID,
session, request proof, chữ ký phản hồi và mã hóa patch hoạt động như trước.
Không yêu cầu seal IPA, Team ID hay App Store receipt cho bản ký ESign/KSign.

API của Astra kiểm tra thiết bị và cấu hình proxy trước khi gửi dữ liệu;
request dùng lại TLS cũng phải đi qua kiểm tra. Sau phản hồi, kiểm tra lại
proxy, môi trường và thế hệ kết nối trước khi chấp nhận dữ liệu.
Các tải ảnh catalog và cấu hình NextDNS từ server cũng đi qua các gate.

## TLS và proxy

Apple yêu cầu pinning chỉ được siết chặt xác thực TLS mặc định. Bản này giữ
kiểm tra hostname, hạn chứng chỉ và chuỗi CA bằng Security.framework trước
khi đối chiếu SHA-256 chứng chỉ. Không có nhánh chấp nhận chứng chỉ chỉ vì
người dùng đã cài/trust CA của một proxy.

ATS `NSPinnedDomains` còn yêu cầu SPKI của intermediate Google WE1 cho riêng
`zynox.click`. Không bật `NSAllowsArbitraryLoads`. Pin public key của WE1:

`kIdp6NNEd8wsugYyyIYFsi1ylMCED3hZbSR8ZFsa/A4=`

Chuỗi live được xác thực hostname/CA độc lập bằng TLS Windows và OpenSSL
ngày 03/12/2026. Hai certificate cross-sign của cùng WE1 được giữ để tương
thích đường dựng trust khác nhau. Không pin một root CA chung. Nếu nhà cung
cấp đổi intermediate/key, cần phát hành app cập nhật pin trước khi đổi;
pin mismatch sẽ chặn kết nối và hiển thị cách thử lại.

CFNetwork settings được kiểm tra ở global và interface-scoped cho HTTP,
HTTPS, SOCKS, PAC và auto-discovery. VPN chỉ định tuyến không bị quy thành
proxy. Luồng local của AirLift/LocalDevVPN không nhận credential API và
không bị áp pin cho domain Astra. Redirect của request API bị từ chối.

Không có API công khai để liệt kê/chặn mọi CA người dùng cài hay xác định
mọi dạng packet capture. Packet capture không giải mã TLS vẫn có thể thấy
metadata mạng. Pinning bảo vệ nội dung khỏi CA MITM, không che IP/lưu lượng.

## Jailbreak và runtime

Kiểm tra chỉ đọc các dấu hiệu bootstrap rootful/rootless kết hợp; theo dõi
library đã load bằng callback dyld; nhận diện tên Frida/Gadget, hook framework,
DYLD injection, debugger và API có owner bất thường. Không thử ghi ra ngoài
sandbox vì chính các engine của Astra có chức năng truy cập container.
Một file package-manager đơn lẻ, VPN, App Group hay quyền ký debug không tự
được coi là jailbreak.

Kiểm tra chạy khi foreground, trước/sau API và ngay tại hàng rào ghi patch.
Dấu hiệu xác định chặn sử dụng trong tiến trình hiện tại, hủy các API đang
chạy và hiển thị màn hình chặn. Không gọi `exit()` hoặc tự ban key.
Theo yêu cầu chủ sở hữu, màn hình chặn toàn app không có ngoại lệ offline,
kể cả người đã đăng nhập. Không mở lại transport khi gate chưa cho phép.

Cấu hình proxy được kiểm tra cục bộ mỗi 250 ms lúc foreground, khi đổi mạng
và ngay trước request. Sự kiện load library Frida/hook đã nhận diện yêu cầu
kiểm tra bất đồng bộ ngay; debugger/filesystem có polling dự phòng mỗi giây.
Khi phát hiện, hủy task và `invalidateAndCancel` toàn phiên URLSession,
kể cả kết nối pooled. Session mới chỉ tạo sau khi gate cho phép lại.
Lỗi URLSession được bỏ metadata URL trước khi trả về UI/log.
Đây không phải cam kết thời gian thực cứng: độ trễ phụ thuộc scheduling iOS,
và không có API công khai thông báo mọi lần thay đổi proxy trong cùng mạng.

Apple nêu rõ app đã bị can thiệp có thể giả kết quả tự kiểm tra. Các heuristic
trên không bảo đảm phát hiện mọi jailbreak hoặc Frida đã đổi tên/ẩn hook.
App Attest cung cấp kiểm chứng từ Apple cho app đã đăng ký App ID; việc dùng
dịch vụ đó cần identity/entitlement của chủ sở hữu. Không ép App Attest lên
IPA re-sign hiện tại hay gọi kết quả local là attestation.

## Kiểm chứng

Test thực thi parser proxy, toàn bộ 16.384 tổ hợp policy môi trường và
mutation fence. CI macOS kiểm tra Apple SecTrust bằng CA/leaf sinh tạm:
chain không tin cậy, sai hostname, đúng CA nhưng sai pin đều bị từ chối;
đúng chain/hostname/pin được phép. Bộ test có sẵn tiếp tục kiểm tra auth,
crypto, recovery, patch transaction và routing engine. Cần thử máy thật với
proxy MITM, đổi Wi-Fi/proxy giữa request, thiết bị jailbreak/Frida và
ESign/KSign + AirLift để xác nhận hành vi trên thiết bị.

## Tài liệu Apple đã đối chiếu

- [Identity Pinning](https://developer.apple.com/news/?id=g9ejcf8y)
- [NSPinnedDomains](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nspinneddomains)
- [SecTrustEvaluateWithError](https://developer.apple.com/documentation/security/sectrustevaluatewitherror(_:_:))
- [CFNetworkCopySystemProxySettings](https://developer.apple.com/documentation/cfnetwork/cfnetworkcopysystemproxysettings())
- [iOS runtime process security](https://support.apple.com/en-ae/guide/security/sec15bfe098e/1/web/1)
- [dyld callback và thread safety](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/dyld.3.html)
- [Establishing your app's integrity](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity)
