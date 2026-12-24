# Challenge 0 – 🎟 Tokenization (NFT): ghi chú

## 1. Đề bài yêu cầu gì?

- Làm quen với Scaffold-ETH 2: chạy chuỗi cục bộ, deploy hợp đồng, mở giao diện, mint một NFT, chuyển NFT cho ví khác.
- Đưa hợp đồng `YourCollectible` lên mạng thử (Sepolia), verify mã nguồn trên Etherscan, đưa giao diện lên Vercel.
- Đây là challenge duy nhất **không phải viết hợp đồng**: `YourCollectible.sol` cho sẵn đã hoàn chỉnh. Phần phải hiểu là
  NFT hoạt động thế nào và quy trình deploy – verify – đưa giao diện lên mạng (năm challenge sau dùng lại đúng quy trình này).

## 2. Hợp đồng `YourCollectible`

Kế thừa bốn hợp đồng của OpenZeppelin:

| Hợp đồng cha | Cho ta điều gì |
|---|---|
| `ERC721` | Chuẩn NFT: mỗi `tokenId` có đúng một chủ (`ownerOf`), chuyển được (`transferFrom`), cấp quyền được (`approve`) |
| `ERC721Enumerable` | Liệt kê được NFT: `totalSupply`, `tokenOfOwnerByIndex` (trang *My NFTs* cần hàm này) |
| `ERC721URIStorage` | Lưu đường dẫn metadata riêng cho từng NFT (`_setTokenURI`) |
| `Ownable` | Lưu chủ hợp đồng (`owner`), là ví đã deploy |

- `tokenIdCounter`: số NFT đã mint. `mintItem` tăng biến này **trước** rồi mới dùng, nên NFT đầu tiên có id 1.
- `mintItem(to, uri)`: ai cũng gọi được (không có `onlyOwner`), nên ai cũng mint được. Hàm dùng `_safeMint`: nếu `to` là
  hợp đồng thì hợp đồng đó phải biết nhận NFT (`onERC721Received`), tránh NFT bị kẹt.
- `_baseURI()` trả về `https://ipfs.io/ipfs/`; `tokenURI(id)` = base + mã băm IPFS truyền vào lúc mint.
- `_update`, `_increaseBalance`, `tokenURI`, `supportsInterface` được `override` chỉ vì nhiều hợp đồng cha cùng định nghĩa.
  Solidity bắt liệt kê đủ các hợp đồng cha có hàm đó, ví dụ `override(ERC721, ERC721Enumerable)`; bên trong chỉ gọi `super`.

## 3. Dữ liệu nào nằm trên chuỗi?

- Trên chuỗi: ai sở hữu token nào, và **đường dẫn** metadata.
- Ngoài chuỗi: file JSON (tên, mô tả, link ảnh) nằm trên IPFS; ảnh nằm trên trang web thường (austingriffith.com), JSON chỉ giữ link.
  Lưu ảnh trên chuỗi quá tốn gas.
- IPFS đánh địa chỉ theo **mã băm của nội dung**: sửa nội dung thì địa chỉ đổi, nên metadata không bị tráo âm thầm.
  Riêng ảnh thì chủ trang web vẫn đổi được.

## 4. Kiểm thử

`yarn test` chạy 3 test chính thức: deploy được hợp đồng; mint xong số dư tăng 1; tra được NFT của một ví theo thứ tự.

## 5. Hỏi – đáp

1. **NFT khác token ERC-20 ở đâu?** ERC-20: mọi đơn vị như nhau, chỉ lưu số dư. ERC-721: mỗi token có id riêng và chủ riêng.
2. **Vì sao phải verify trên Etherscan?** Trên chuỗi chỉ có bytecode. Verify là biên dịch lại mã nguồn và so khớp bytecode, để ai
   cũng đọc và kiểm tra được. Bộ chấm của Speedrun Ethereum cũng tải mã nguồn từ đó để chạy test.
3. **Ví deploy và ví MetaMask khác gì nhau?** Ví deploy do Scaffold-ETH tạo để ký giao dịch deploy từ dòng lệnh, khóa riêng được mã
   hóa bằng mật khẩu. MetaMask dùng trên trình duyệt để đăng nhập và ký.
4. **Vì sao cần Sepolia ETH?** Mỗi giao dịch tốn gas. Sepolia là mạng thử nên ETH ở đó không có giá trị, xin được từ faucet.
5. **Ai mint được?** Bất kỳ ai. Muốn giới hạn thì thêm `onlyOwner` hoặc thu phí trong `mintItem`.
