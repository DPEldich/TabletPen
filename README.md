# TabletPen cho macOS

Mở `dist/TabletPen.app` để viết tay. Ban đầu, tệp mới dùng giấy caro A4 dọc (210 × 297 mm). Tệp ghi chú thường có thể chứa nhiều trang. Các ghi chú tạo từ phiên bản 1.0 và 1.1 mở thành các tệp riêng có một trang.

## FREEDRAW

- Rê chuột đến góc trên trái và nhấn **FREEDRAW** cạnh cụm Hoàn tác và Làm lại. Lần đầu, ứng dụng tạo một tệp riêng có đúng **một trang 1920 × 1055 px**. Nhấn lại để quay về tệp thường. Lần sau, nút này mở lại tệp FREEDRAW gần nhất. Để bắt đầu bản vẽ khác, chọn **Tệp → FREEDRAW mới**.
- Viết sát mép, vẽ qua đường đứt nét hoặc kéo đối tượng sang vùng mờ để mở rộng trang theo từng khối **1920 × 1055 px** về bên trái, phải, trên hoặc dưới. Nét vẽ liền mạch và mức thu phóng giữ nguyên. **⌘Z** hoàn tác cả nét và phần mở rộng đi kèm.
- Cuộn hoặc giữ **Space** và kéo để đi đến vùng trống. Chỉ di chuyển khung nhìn sẽ không làm tăng kích thước trang đã lưu. Nhấn kích thước trên thanh dưới hoặc **⌘1** để xem toàn bộ trang.
- **⌘G** vẫn đổi được màu nền và đường kẻ. Các lệnh thêm, nhân đôi, đổi khổ và quản lý trang được tắt trong FREEDRAW. **⌘P** xuất toàn bộ vùng đã mở rộng thành một trang PDF, không có đường phân cách giữa các khối.

## Màu mặc định

Ghi chú thường và FREEDRAW dùng nền giấy `#F6F2E9`, lưới hoặc dòng kẻ `#DAD2C4` và mực `#2B2722`. Các nét cũ và bảng màu đã lưu giữ nguyên. Để chọn lại mực mặc định, nhấp đúp vào ô màu trên thanh công cụ rồi chọn ô **Mực mặc định** cạnh nút **Màu tùy chỉnh…**.

## Khổ giấy và cách hiển thị

- Nhấn **⌘G** hoặc **••• → Kiểu giấy → Khổ giấy** để chọn A4 (210 × 297 mm), B4 ISO (250 × 353 mm), A3 (297 × 420 mm) hoặc **16:9 · 1920 × 1080**. Với A4, B4 và A3, chọn **Giấy dọc** hoặc **Giấy ngang** trong menu **Kiểu giấy**.
- Để lưu khổ mặc định, nhấn **⌘G → Mặc định cho tệp mới** và chọn khổ mong muốn. Lựa chọn này được giữ khi mở lại ứng dụng và không thay đổi tệp cũ. Trang thêm vào ghi chú đang viết tiếp tục kế thừa khổ của trang trước.
- Giấy **16:9** luôn nằm ngang. Chế độ **Fill (⌘2)** hiện đủ trang, vừa khít vùng vẽ 1920 × 1080 ở mức 100%. Cửa sổ khác tỷ lệ sẽ có lề để giữ đúng hình dạng. Nhấn **⌃⌘F** để vào toàn màn hình và **Tab** để ẩn công cụ. Cuộn vẫn cho phép chuyển giữa các trang nếu tệp có nhiều trang.
- Khi đổi khổ hoặc hướng giấy, nội dung giữ nguyên chiều đọc và vị trí khi còn đủ chỗ. Nếu vượt mép giấy, ứng dụng dịch chuyển cả nhóm và chỉ thu nhỏ theo tỷ lệ khi cần. Nhấn **⌘Z** để khôi phục. Các trang PDF nhập vào giữ nguyên kích thước gốc.
- Nhấn phần trăm thu phóng trên thanh dưới hoặc mở **Hiển thị**. **Fit (⌘1)** hiện trọn trang giữa hai thanh công cụ. Ở vùng vẽ 1920 × 1080, chiều cao khả dụng là 952 điểm. Nhấn **Tab** để ẩn thanh công cụ và tăng chiều cao khả dụng lên 1048 điểm.
- Với A4, B4, A3 và PDF, **Fill (⌘2)** phủ kín cửa sổ mà vẫn giữ tỷ lệ giấy. Cuộn để xem phần còn lại. **⌘0** vừa chiều rộng với lề hai bên. Mở khóa khung nhìn trước khi đổi mức thu phóng.

## Cuộn dọc liên tục

- Cuộn bằng hai ngón trên trackpad, dùng con lăn chuột hoặc giữ Space và kéo để đi qua các trang. Các trang A4, B4, A3, 16:9 và PDF trong cùng tệp nối tiếp nhau theo chiều dọc. Bạn có thể đặt bút lên bất kỳ trang nào đang hiện. Mỗi nét thuộc về trang nơi bạn đặt bút.
- Mặc định, khi bạn nhấc bút sau khi viết vào khoảng hai dòng cuối (18 mm) của trang ghi chú cuối cùng, TabletPen thêm một trang cùng khổ, hướng và kiểu giấy ngay bên dưới. Trên trang PDF cuối cùng, vùng kích hoạt chiếm tối đa 8% chiều cao và trang mới là A4 trắng. Cuộn để tiếp tục viết. Trang đang viết giữ nguyên vị trí.
- Cuộn để đọc, tẩy, di chuyển hoặc dán nội dung không tạo thêm trang. Nếu đã có trang tiếp theo thì viết thêm ở cuối trang trước cũng không làm tăng số trang.
- Vào **Trang → Tự thêm trang khi viết gần cuối** để bật hoặc tắt. TabletPen nhớ lựa chọn này khi mở lại.
- Trang tự thêm được lưu và xuất PDF như trang thường. Nếu muốn bỏ trang trống cuối tệp, nhấn số trang bên dưới, chọn **… → Xóa trang**.

## Tệp và trang

- Rê chuột đến gần góc trên trái để hiện các nút tệp. Nhấn biểu tượng thư mục hoặc **⌘O** để mở thư viện. Tìm theo tên hoặc lọc theo thư mục. Chọn một hàng để mở tệp. Nhấn **…** bên cạnh tệp để đổi tên, nhân đôi, chuyển thư mục, xuất PDF hoặc đưa vào Thùng rác của macOS.
- Để tạo thư mục trong thư viện, chọn **… → Chuyển đến thư mục → Thư mục mới…**. Thư mục là nhóm tệp trong ứng dụng và chỉ xuất hiện khi có tệp bên trong.
- Nhấn **+** ở cạnh dưới để thêm trang ngay sau trang hiện tại. Trang mới dùng cùng khổ, hướng và kiểu giấy với trang trước. Sau trang PDF, trang mới là giấy A4 trắng.
- Nhấn số trang để xem ảnh thu nhỏ. Chọn **…** cạnh một trang để chèn thêm, nhân đôi, đổi thứ tự hoặc xóa trang. Mỗi tệp giữ ít nhất một trang. Xóa trang sau khi xác nhận sẽ không thể hoàn tác.
- Để chuyển một cụm, chọn bằng V hoặc L và nhấn **⌘C** hoặc **⌘X**. Chuyển trang hoặc mở tệp khác, nhấn **⌘V** và kéo cụm đến vị trí muốn đặt. Các nét và ảnh vẫn chỉnh sửa được. Nếu cụm quá lớn cho trang đích, TabletPen thu nhỏ theo tỉ lệ.

## Ảnh chụp màn hình

- Rê chuột đến góc trên trái để hiện cụm **Chụp vùng màn hình**, **Chèn ảnh từ tệp** và **Dán**. Dùng được trên giấy thường, trang PDF và FREEDRAW.
- Nhấn **⇧⌘S**. TabletPen tạm ẩn để bạn kéo chọn vùng cần chụp trong ứng dụng khác. Nhấn **Space** để chọn cửa sổ hoặc **Esc** để hủy. Khi chụp xong, TabletPen hiện lại và chọn ảnh vừa chèn. Nếu macOS yêu cầu quyền ghi màn hình, bạn có thể cấp quyền hoặc dùng cách dán bên dưới.
- Để dán ảnh có sẵn, nhấn **⌘V**. Bạn cũng có thể chụp một vùng vào bảng nhớ tạm bằng **⌃⇧⌘4**, kéo tệp ảnh từ Finder vào vị trí muốn đặt hoặc nhấn **⌘I** để chọn tệp.
- Nhấn **V** rồi bấm ảnh. Kéo bên trong để di chuyển, kéo một trong tám chấm để đổi kích thước theo tỉ lệ. Kéo tay nắm tròn phía trên để xoay. Giữ **Shift** sau khi bắt đầu xoay để căn theo bước 15°.
- Nhấn **Cắt ảnh** trên thanh nổi rồi kéo cạnh hoặc góc. Mỗi lần thả tay lưu một bước chỉnh sửa. Kéo mép ra ngoài để lấy lại phần đã cắt. Nhấn **Return** hoặc bấm lại nút cắt để kết thúc. **Esc** khi đang kéo hủy lần kéo đó. **⌘Z** hoàn tác bước vừa lưu.
- Thanh nổi còn có **Nhân đôi**, **Sao chép**, **Đưa lên trên cùng**, **Đưa xuống dưới cùng**, **Khóa** và **Xóa**. Ảnh khóa được bỏ qua khi khoanh chọn, di chuyển và xóa đối tượng. Nhấn **V**, bấm vào ảnh rồi bấm ổ khóa để mở lại.
- Nhấn **B** để viết lên ảnh. Muốn các nét cũ hiện lên trên ảnh, chọn **Đưa xuống dưới cùng**. Bản sao trong TabletPen vẫn chỉnh được vùng cắt và góc xoay. Khi dán sang ứng dụng khác, ảnh được cung cấp dưới dạng PNG.

## Nhập và xuất PDF

- Nhấn **⇧⌘I** hoặc chọn **Tệp → Nhập PDF**. TabletPen tạo một tệp mới chứa toàn bộ các trang theo thứ tự gốc, giữ kích thước vùng hiển thị và hướng của từng trang. Bản PDF được sao chép vào thư viện. Viết, tô màu hoặc chèn ảnh trực tiếp lên trang. Tẩy chỉ tác động lên nét viết thêm.
- Nhấn **⌘P** để xuất tất cả các trang của tệp hiện tại theo thứ tự trong thư viện, gồm nội dung PDF, nét viết, ảnh và các trang ghi chú theo đúng khổ và hướng giấy. Để chỉnh sửa tiếp, giữ tệp trong thư viện TabletPen.
- Chỉ nhập PDF mở được mà không cần nhập mật khẩu. TabletPen dùng nội dung trang làm nền tĩnh. Biểu mẫu tương tác, chú thích PDF riêng và chữ ký số có thể không được giữ trong bản xuất. Nên lưu ra tệp khác để giữ nguyên bản gốc.

## Vẽ hình

- Rê chuột đến góc trên phải và nhấn nút **Hình dạng** (hình vuông và hình tròn). Chọn mẫu rồi kéo trên giấy. Phím **S** dùng lại mẫu gần nhất.
- Bảng có 24 mẫu chia thành ba hàng. Hàng đầu gồm đường liền, nét đứt, nét chấm, gạch chấm, mũi tên và đường có đầu tròn. Hàng giữa gồm hình tròn, elip, viên nhộng, chữ nhật, vuông và ba kiểu tam giác. Hàng cuối gồm hình thoi, các đa giác từ 5 đến 10 cạnh và ngôi sao.
- Rê chuột lên biểu tượng để xem tên hình. Bạn cũng có thể dùng các phím mũi tên để di chuyển trong bảng, nhấn **Return** để chọn hoặc **Esc** để đóng.
- Chọn màu và cỡ nét trước khi vẽ. Bắt đầu kéo hình rồi giữ **Shift** để căn đường thẳng hoặc mũi tên theo góc 45° hoặc giữ chiều rộng bằng chiều cao. Nhấn **Esc** trong khi kéo để hủy.
- Mỗi hình có viền và phần trong suốt. Nhấn **V**, bấm vào viền rồi kéo để chuyển vị trí. Kéo chấm ở góc dưới bên phải để đổi kích thước. Dùng **⌘C**, **⌘X**, **⌘V** để chuyển hình giữa các trang. Tẩy cả nét xóa trọn hình, còn tẩy đoạn cắt đường viền thành các nét riêng.

## Sử dụng

- Rê chuột đến góc trên trái để hiện cụm **Tệp và cài đặt** cùng cụm **Hoàn tác và Làm lại** ngay bên phải.
- Thanh giữa mép trên có bút viết, bút highlight và các tùy chọn cho công cụ đang dùng. Rê đến góc trên phải để hiện cụm **Tẩy và Chọn vùng** cùng nút **Hình dạng** riêng. Các nút ở giữa và bên phải phóng to nhẹ khi rê chuột lên.
- Nhấn **••• → Kiểu giấy** ở góc trên trái để đổi giữa **Caro**, **Kẻ ngang** và **Trắng**. Nét viết và ảnh vẫn giữ nguyên.
- Mặc định chỉ trang đang chọn thay đổi. Để đồng bộ các trang ghi chú trong tệp, nhấn **⌘G**, tích **Áp dụng cho tất cả các trang** rồi chọn kiểu giấy. Bạn có thể chọn lại kiểu đang dùng để sao chép cả màu nền và thông số đường kẻ. Các trang nền PDF giữ nguyên.
- Khi ô này còn được tích, các lần chỉnh màu, đường kẻ, khổ hoặc hướng giấy cũng áp dụng cho cả tệp. Khổ và hướng chỉ thay đổi khi bạn chọn các mục đó. Nhấn **⌘Z** ngay sau khi đổi để hoàn tác cả lượt. Bỏ tích để quay về chỉnh từng trang. Khi chuyển sang tệp khác, ứng dụng tự bỏ tích.
- Nhấn mũi tên cạnh bút trên thanh giữa để chọn đầu bút. Nhấn biểu tượng ba vạch để đổi độ dày. **Bút máy** dùng ngòi nghiêng để tạo nét thanh đậm theo hướng viết. **Highlight** có đầu phẳng và màu trong suốt. Để tô thẳng theo chiều ngang hoặc dọc, giữ **Option** khi đặt bút hoặc nhấn **Shift** sau khi bắt đầu tô. Mỗi bút nhớ màu đang dùng và cỡ riêng trong phiên làm việc.
- Trên giấy, tâm con trỏ là điểm đặt bút. Đầu bút đổi theo màu, cỡ nét và mức thu phóng. Vòng viền quanh nét rất mảnh chỉ giúp định vị đầu bút. Tẩy có vòng tròn riêng theo cỡ tẩy.
- Với thiết bị gửi tín hiệu bút cảm ứng cho macOS, mỗi lần đặt bút tạo một nét riêng. Bạn có thể nhấc bút và chấm dấu liên tục. TabletPen giữ điểm chạm đầu tiên, lọc rung nhẹ lúc chạm và bỏ qua vị trí rê trên không khi nhấc bút. Nhấn **⌘Z** để hoàn tác từng nét.
- Khi viết nhanh bằng bút viết, bút nét mảnh hoặc bút máy, ứng dụng hiển thị mực trên một lớp riêng bám theo vị trí bút mới nhất. Mỗi lần nhấc bút, nét được ghi ngay vào trang. Bút highlight vẫn dùng chế độ hòa màu với nền giấy.
- Nhấn **1–6** để chọn ô màu tương ứng từ trái sang phải trên thanh công cụ, hoặc bấm trực tiếp vào ô màu. Phím số bỏ qua ô trống và nút **+**. Nhấp đúp hoặc bấm chuột phải vào ô để thay màu bằng một màu có sẵn hoặc **Màu tùy chỉnh…**.
- Nhấn **+** để thêm ô trống và mở bảng màu. Nhấn **Esc** để chọn sau, rồi bấm vào vòng tròn nét đứt khi cần. Mỗi công cụ vẽ có tối đa **6 ô** và lưu bảng màu riêng trên máy. Để bỏ một ô đã thêm, mở bảng màu của ô đó và chọn **Xóa ô**.
- Nhấn **Tẩy** hoặc **E** để tẩy một lượt. Nhấc bút hoặc thả chuột để tự động trở về đầu bút viết gần nhất, giữ nguyên màu và độ dày. **Tẩy cả nét** xóa trọn nét chạm vào. **Tẩy đoạn** có ba cỡ nhỏ, vừa, lớn. Quét qua giữa nét để tách thành các phần có thể chọn riêng. Ứng dụng nhớ chế độ tẩy gần nhất. Công cụ tẩy giữ nguyên ảnh.
- **Giữ Ctrl (⌃) và rê chuột hoặc bút** trên giấy để tẩy liên tục mà không cần nhấn chuột hay chạm đầu bút. Khi còn giữ Ctrl, bạn có thể nhấc bút rồi tiếp tục tẩy. Thả Ctrl để trở về bút viết. Nhấn **Esc** để hủy lượt tẩy trên trang hiện tại hoặc **⌘Z** sau khi thả Ctrl để hoàn tác lượt tẩy trên trang đó.
- Giữ **Shift** trước khi kéo chuột trái để chọn theo khung bằng bất kỳ công cụ nào. Thả chuột, kéo trong khung để di chuyển hoặc nhấn **Esc** để bỏ chọn. Công cụ đang dùng vẫn được giữ nguyên.
- **Nhấp chuột phải** lên nét viết, đường viền hình hoặc ảnh để xóa một đối tượng trên cùng. Nhấn **⌘Z** để hoàn tác. Nền PDF và các đối tượng bên dưới vẫn giữ nguyên.
- **Giữ chuột phải và kéo** để xóa liên tục tất cả nét, hình và ảnh đường kéo chạm vào trên trang bắt đầu, kể cả các đối tượng chồng nhau. Bạn có thể bắt đầu từ chỗ trống. Nhấn **Esc** khi đang kéo để hủy hoặc **⌘Z** sau khi thả chuột để khôi phục cả lượt xóa.
- Nhấn **V** rồi kéo khung hoặc **L** rồi khoanh tự do từ một khoảng trống. Vùng chọn lấy các nét có ít nhất nửa chiều dài bên trong và các ảnh có tâm bên trong. Giữ Option khi bắt đầu để khoanh đè lên nội dung. Giữ Shift và bấm từng đối tượng để thêm hoặc bỏ chọn.
- Kéo trong khung xanh để di chuyển cả cụm. Kéo chấm xanh góc dưới phải để đổi kích thước theo tỉ lệ. Nhấn ⌘D để nhân đôi, Delete để xóa hoặc Esc để bỏ chọn. Thao tác với cả cụm có thể hoàn tác một lần bằng ⌘Z.
- Mở **•••** để tạo tệp, chèn ảnh, nhập hoặc xuất PDF, ẩn công cụ hoặc xóa nội dung trang sau khi xác nhận.
- Rê chuột đến gần chính giữa mép dưới để hiện thanh trang. Thanh này tự ẩn khi bạn rê chuột ra xa. Bạn có thể thu phóng, chuyển trang, quản lý trang, thêm trang và khóa khung nhìn ở đây. Khi khóa, bạn vẫn có thể viết và tẩy. Nhấn **Tab** để ẩn hoặc hiện toàn bộ công cụ.
- Cuộn để di chuyển trên trang. Chụm hai ngón trên trackpad hoặc giữ ⌘ khi cuộn để thu phóng. Bấm vào tỉ lệ phần trăm nếu muốn xem toàn trang.

| Phím | Thao tác |
| --- | --- |
| B / M / F / H | Bút viết / bút nét mảnh / bút máy / highlight |
| S | Dùng lại hình gần nhất |
| Giữ Ctrl và rê | Tẩy liên tục, thả Ctrl để viết tiếp |
| E rồi 1 / 2 / 3 / 4 | Tẩy cả nét / tẩy đoạn nhỏ / vừa / lớn |
| V / L | Chọn theo khung / khoanh tự do |
| ⌘C / ⌘X / ⌘V | Sao chép / cắt / dán cụm |
| ⌘A / ⌘D | Chọn tất cả / nhân đôi phần đã chọn |
| 1 đến 6 | Chọn ô màu từ trái sang phải |
| ⌥1 đến ⌥5 | Cỡ nét từ nhỏ đến lớn |
| Tab | Ẩn hoặc hiện công cụ |
| Giữ Space và kéo | Di chuyển trang |
| ⌘G | Đổi kiểu giấy |
| ⌘N / ⌘O / ⌘R | Tạo / mở / đổi tên ghi chú |
| ⇧⌘N / ⇧⌘O | Thêm trang / quản lý trang |
| ⌘[ / ⌘] hoặc Page Up / Page Down | Trang trước / trang sau |
| ⇧⌘S | Chụp vùng màn hình và chèn vào trang |
| ⌘I / ⇧⌘I / ⌘P | Chèn ảnh / nhập PDF / xuất toàn bộ tệp PDF |
| ⌘Z / ⇧⌘Z | Hoàn tác / làm lại |
| ⌘0 / ⌘1 / ⌘2 | Vừa chiều rộng / Fit / Fill |
| ⌃⌘F | Toàn màn hình |

## Mở, lưu và thoát

TabletPen đọc tệp vừa dùng trong khi macOS khởi tạo giao diện. Với trang nhiều nét, ảnh hoặc PDF, ứng dụng chuẩn bị trước phần trang sắp hiển thị trên luồng nền. Khi tệp lớn cần thêm thời gian, cửa sổ hiển thị “Đang mở ghi chú…” và bạn vẫn có thể đóng ứng dụng.

Khi bạn mở thư viện lần đầu, TabletPen đọc thông tin tệp trên luồng nền để lập danh sách. Ứng dụng tạo ảnh thu nhỏ cho các hàng đang hiển thị và giữ lại một số tệp vừa xem trong bộ nhớ. Lần đầu mở một tệp lớn có thể mất thêm thời gian để đọc nét vẽ. Bạn vẫn có thể viết trên trang hiện tại đến khi trang mới hiện ra. Nếu bạn chọn liên tiếp nhiều tệp, ứng dụng mở tệp được chọn cuối cùng.

Khi chuyển tệp, TabletPen tiếp tục lưu tệp cũ trên luồng nền. Nếu quay lại trước khi lưu xong, bạn vẫn thấy các nét vừa viết. Khi đóng ứng dụng, TabletPen chờ lưu xong tất cả các tệp đã sửa.

Bấm nút đỏ, **⌘W** hoặc **⌘Q** để đóng TabletPen. Ứng dụng chốt nét tại điểm cuối đã nhận trên trang, tạm ngừng nhận nét mới và lưu trên luồng nền. Nếu không có thay đổi cần lưu, ứng dụng bỏ qua bước ghi tệp. Nếu lưu lâu, cửa sổ hiển thị “Đang lưu ghi chú…”. Khi đang toàn màn hình, TabletPen chờ lưu xong rồi thoát toàn màn hình trước khi đóng cửa sổ.

Từ bản 1.4.4, kể cả khi bạn vừa tự thoát toàn màn hình và không dùng bút, TabletPen chờ thao tác bấm nút kết thúc rồi mới đóng cửa sổ. Ứng dụng kiểm tra ngay ở lượt xử lý tiếp theo và chỉ chờ thêm nếu AppKit còn giữ cửa sổ, tối đa khoảng 0,25 giây. Trong lúc chờ, giao diện vẫn xử lý sự kiện của macOS.

Nếu ghi tệp thất bại, cửa sổ vẫn mở. Hãy xử lý lỗi được báo rồi đóng lại để thử lưu lần nữa. Nếu macOS không hoàn tất chuyển chế độ trong 10 giây, ứng dụng hủy yêu cầu đóng. Bạn có thể nhấn **⌃⌘F** để thoát toàn màn hình rồi thử lại.

### Lưu trữ và sao lưu

TabletPen tự lưu tại `~/Library/Application Support/TabletPen/Pages/`. Từ bản 1.5.0, mỗi sổ mới nằm trong một thư mục `<UUID>.tabletpen`. Tệp `note.sqlite` chứa danh sách trang, thiết lập giấy, các khối nhị phân tối đa 128 đối tượng và dữ liệu ảnh gốc. Các bản sao cùng mã ảnh trong một sổ dùng chung dữ liệu ảnh, mỗi bản có thể cắt và xoay riêng. Sổ nhập từ PDF giữ thêm `source.pdf`.

Mỗi lần lưu cập nhật các phần thay đổi trong một giao dịch SQLite. Khi mở thư viện, ứng dụng đọc mục lục của từng sổ và chỉ cần trang đầu để dựng ảnh bìa. Khi mở một sổ, ứng dụng đọc và kiểm tra dữ liệu của tất cả các trang. Với sổ nhiều trang, tọa độ nét được chuyển thành mảng điểm khi cần dùng từng trang. Mỗi trang nhớ tối đa 100 bước hoàn tác trong phiên.

**Trước khi nâng cấp, hãy thoát ứng dụng và sao chép toàn bộ thư mục `Pages`.** Dùng cách này cả khi sao lưu định kỳ. Mở xem một sổ cũ vẫn giữ định dạng cũ. Lần lưu đầu tiên sau khi sửa có thể lâu hơn và cần thêm dung lượng. TabletPen ghi bản mới ở vị trí tạm, đọc lại để kiểm tra rồi mới đưa vào sử dụng. Bản JSON trước khi chuyển đổi được giữ trong sổ dưới tên `original.json`. Nếu không di chuyển được tệp cũ, ứng dụng giữ tệp đó tại vị trí cũ.

**Bản 1.4.6 và các bản trước không đọc được các thay đổi trong `note.sqlite`.** Để phục hồi về thời điểm trước chuyển đổi, thoát ứng dụng, sao lưu hiện trạng và di chuyển cả thư mục sổ mới ra ngoài `Pages`. Với sổ thường hoặc FREEDRAW, sao chép `original.json` thành `Pages/<UUID>.json`. Với sổ PDF, tạo lại `Pages/<UUID>.tabletpen/`, sao chép `source.pdf` vào đó và sao chép `original.json` thành `note.json`. Thay `<UUID>` bằng mã trong tên thư mục sổ. Giữ lại thư mục mới để có thể trở lại bản đã sửa bằng 1.5.0.

## Biên dịch

Dự án dùng Swift Package Manager và AppKit, không cần thư viện ngoài. Với macOS và Command Line Tools có Swift 5.9 trở lên, chạy `./build.sh` để tạo bản phát hành ký cục bộ trong `dist/`. Chạy `./test.sh` để kiểm tra lưu dữ liệu, thao tác nét và xuất PDF.

Chạy `./Scripts/test-storage.sh` để kiểm tra chuyển đổi, đọc lại, nhân bản, tính toàn vẹn và phục hồi sau lỗi ghi. Chạy `TRIALS=3 ./Scripts/benchmark-storage.sh` để đo dung lượng, thời gian mở lại và lưu thêm nét với 10.000 nét, mỗi nét 33 điểm, có hoặc không có 3 MiB dữ liệu ảnh giả lập. Có thể truyền thư mục mã nguồn Swift của bản cũ làm đối số đầu tiên. Phép đo dùng sổ mới trong thư mục tạm, không tính thời gian chuyển đổi lần đầu hay giải mã ảnh để hiển thị.

Để thử quy trình đóng, chạy `./Scripts/test-close.sh`. Bộ kiểm tra mở cửa sổ AppKit và dùng ghi chú tạm. Chạy `./Scripts/test-close.sh opening-close dense-close` để thử đóng khi trang chưa hiện và ngay sau khi viết trên trang có 3.000 nét. Lệnh `./Scripts/test-close.sh full-exit-red` chỉ thử vào rồi thoát toàn màn hình và bấm nút đỏ khi không có tín hiệu bút. Bài thử kiểm tra cả dữ liệu trên đĩa và việc giải phóng cửa sổ trước khi thoát. Để xem nhật ký đóng ứng dụng, chạy `/usr/bin/log show --last 15m --predicate 'subsystem == "local.tabletpen.editor" AND category == "Close"'`. Nhật ký này không ghi tên hoặc nội dung ghi chú.

## Kiểm tra khi bút trễ hoặc máy đứng lúc đóng

TabletPen 1.6.1 ghi số MiB đang dùng và mức đỉnh của riêng tiến trình khi mở, mỗi phút, khi macOS báo thay đổi áp lực bộ nhớ, lúc yêu cầu đóng và sau khi đóng cửa sổ. Nhật ký còn tổng hợp số sự kiện kéo hoặc điểm bút, số lần trễ hơn khoảng 33 ms và độ trễ lớn nhất từ dấu thời gian sự kiện đến khi vùng viết nhận nó. Phép đo này chưa bao gồm thời gian màn hình hiển thị nét. Ứng dụng không ghi tọa độ, tên hoặc nội dung sổ vào các mục chẩn đoán này.

Xem các lần đo và trình tự đóng trong một giờ vừa qua bằng lệnh sau.

```sh
/usr/bin/log show --last 1h --style compact --predicate 'process == "TabletPen" AND subsystem == "local.tabletpen.editor" AND (category == "Memory" OR category == "Close")'
```

Chạy `./Scripts/benchmark-soak.sh` để mô phỏng viết 6 phút với 360 nét mỗi phút, tự lưu vào thư mục tạm, đo RAM rồi đọc lại và so sánh toàn bộ trang. Có thể truyền số phút làm đối số đầu tiên. Bài này không mở cửa sổ hay gửi sự kiện ra hệ thống. Chạy `./Scripts/test-close.sh dense-idle` để thử riêng việc đóng cửa sổ sau khi đã nhấc bút và tự lưu trên trang 3.001 nét. Hai bài thử không thay thế việc kiểm tra bút thật qua WindowServer.

## Đo hiệu năng

Từ bản 1.6.0, TabletPen giới hạn số nét xem trước chờ chuyển sang ảnh trang và cập nhật đồng thời các vùng ảnh độc lập khi nhấc bút sau một nét dài. Mỗi lần nhấc bút vẫn tạo một bước hoàn tác. Khi kéo từ 512 đối tượng trở lên, ảnh xem trước tạm thời có cạnh dài tối đa 1080 px. Khi thả, ứng dụng vẽ lại từ dữ liệu gốc ở độ phân giải của trang.

Chạy `TRIALS=3 ./Scripts/benchmark-ink.sh` để thử nhịp viết trên màn hình mục tiêu 15,6 inch, 1920 × 1080, 1×, 60 Hz. Mỗi lượt dùng một cửa sổ AppKit với trang 10.000 nét. Bộ thử gửi sự kiện chuột mô phỏng trực tiếp vào vùng viết, kiểm tra 61 nét mới, tọa độ từng điểm và việc dọn lớp xem trước sau khi ngừng viết. Mỗi lượt có 216 nhịp, gồm 20 nhịp cuối chờ cập nhật sau khi nhấc bút. Có thể truyền thư mục chứa mã nguồn Swift bản cũ làm đối số đầu tiên.

Số lần `work` vượt 16,67 ms cho biết khi nào xử lý sự kiện và gửi lệnh hiển thị mất hơn một chu kỳ ở 60 Hz. Chỉ số `gap` đo khoảng cách giữa hai lần bộ hẹn giờ được gọi, gồm cả thời gian luồng chính bận giữa hai lần đó. Khoảng cách trên 25 ms được báo riêng. Hai chỉ số này chưa đo thời điểm điểm ảnh sáng lên hoặc độ trễ của bút thật. Nhãn `[target]` xác nhận độ phân giải, tỉ lệ và tần số do macOS báo, kích thước vật lý cần xác minh riêng.

Chạy `TRIALS=3 ./Scripts/benchmark-library.sh` để đo thời gian mở thư viện, hiện đủ danh sách, chuyển tệp ngay sau khi viết và quay lại tệp vừa xem. Mỗi lượt dùng 250 tệp tạm, trong đó 18 tệp có 3.000 nét mỗi tệp. Chương trình đo cả khoảng thời gian dài nhất giữa hai lần bộ hẹn giờ trên luồng giao diện chạy và kiểm tra nét cuối trên đĩa sau khi đóng.

Chạy `TRIALS=3 ./Scripts/benchmark-lifecycle.sh` để đo mở và đóng với ghi chú không sửa, ghi chú nhỏ vừa viết, thư viện 13 tệp và trang 3.000 nét. Để đo thêm trang 10.000 nét, chạy `SCENARIOS="clean small library dense large" TRIALS=7 ./Scripts/benchmark-lifecycle.sh`. Có thể truyền thư mục chứa mã nguồn Swift của bản cũ làm đối số đầu tiên để so sánh bằng cùng một phép đo.

Mỗi lượt dùng tiến trình riêng và ghi chú tạm. Cửa sổ thử ưu tiên màn hình 1920 × 1080, tỉ lệ 1×, 60 Hz. Đối chiếu thông tin màn hình thực tế ở cuối dòng. Nhãn `[fallback]` cho biết cửa sổ nằm trên màn hình khác cấu hình đích. Kích thước vật lý 15,6 inch cần được xác nhận riêng.

- `ready` đo từ lúc khởi tạo bộ điều khiển ứng dụng đến khi trang đã nhận tiêu điểm và gửi lệnh hiển thị. Thời gian tạo tiến trình và độ trễ vật lý của màn hình nằm ngoài khoảng đo.
- `willClose` và `willTerminate` cùng tính từ yêu cầu đóng đến khi AppKit báo sắp đóng cửa sổ và sắp thoát ứng dụng. Các bài đo chạy ở chế độ cửa sổ.
- `longest close run-loop gap` là khoảng cách dài nhất giữa các lần bộ hẹn giờ trên luồng giao diện chạy trong lúc đóng. Sau khi đo, chương trình đọc lại tệp để kiểm tra số nét và nét cuối.

Chạy `./Scripts/benchmark.sh` để đo trên cửa sổ AppKit 1440 × 900 với trang thử 4.000 nét và tệp PDF do chương trình tự tạo. Các bài đo gồm kéo, xoay và viết lên ảnh thử 4K, 100 lần vẽ qua mép trái FREEDRAW và nhấc bút, viết nhanh với 4 điểm bút mỗi khung hình, 300 lần chạm và nhấc bút xen kẽ dấu chấm với nét ngắn, tẩy, cuộn, thu phóng, khoanh chọn tự do, kéo ghi chú trên PDF, quay lại trang vừa xem và đổi giấy cho 1.000 trang. Phép đo dùng dữ liệu tạm, không mở thư viện ghi chú cá nhân. Mỗi dòng báo trung vị, phân vị 95 và thời gian lớn nhất tính bằng mili giây. Thời gian này gồm xử lý sự kiện, cập nhật cửa sổ và gửi lệnh vẽ cho Core Animation. Các lần cập nhật trang sau khi ngừng viết có thể diễn ra ngoài khoảng lấy mẫu. Độ trễ của bút vật lý và thời gian màn hình hiển thị không nằm trong phép đo.

## Bảng vẽ CLUBLU T605

Chỉ chạy **một** bản ClubluDriver. TabletPen 1.6.1 cảnh báo khi thấy nhiều bản cùng chạy. Ứng dụng giữ nguyên chế độ gộp sự kiện di chuyển của AppKit trong suốt phiên viết và vẫn chốt từng nét khi nhấc bút.

Bản thử `dist/Clublu-2.1.2/ClubluDriver.app` dùng sự kiện chuột thông thường khi TabletPen ở phía trước. Driver vẫn dùng lực bút để xác định lúc chạm và nhấc, rồi gửi vị trí chạm cuối khi nhấc. Với ứng dụng khác, driver gửi lại sự kiện bảng vẽ có lực và độ nghiêng. Nếu chuyển ứng dụng khi đang viết, chế độ mới áp dụng sau khi nhấc bút.

Thoát các bản driver cũ trước khi mở bản thử. macOS có thể yêu cầu cấp lại **Giám sát đầu vào** và **Trợ năng** cho bản mới. Muốn quay lại, thoát bản thử rồi mở một bản cũ. Các bản 2.1.1 trở về trước không kiểm tra khóa của bản mới nên vẫn có thể chạy trùng nếu mở sau.

Để tạo lại bản thử, chạy `./Scripts/build-clublu.sh` với đường dẫn đến thư mục mã nguồn ClubluDriver 2.1.1 nếu cần. Lệnh áp dụng bản vá trên bản sao tạm, chạy kiểm thử và tạo ứng dụng trong `dist/Clublu-2.1.2`. Mã nguồn gốc và ứng dụng trong Applications được giữ nguyên.

Chạy `./Scripts/test-clublu.sh` để thử với mã nguồn ClubluDriver 2.1.1 có sẵn trên máy. Có thể truyền đường dẫn đến thư mục mã nguồn driver làm tham số đầu tiên. Bài thử chuyển các gói T605 mô phỏng qua bộ giải mã, bộ lọc lực, phần tạo sự kiện và vùng viết. Bản thử không mở thiết bị USB và chuyển sự kiện thẳng vào vùng viết thử. Nó kiểm tra cả việc mất gói, nhả phím, kết nối lại và dừng luồng đọc. Cần thử bút thật để đánh giá độ trễ từ tay đến màn hình.
