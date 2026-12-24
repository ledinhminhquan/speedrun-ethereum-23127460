# Challenge 2 – Token Vendor: ghi chú

## 1. Đề bài yêu cầu gì?

- Viết token ERC-20 `YourToken` (tên "Gold", ký hiệu "GLD") với nguồn cung cố định 1000 token.
- Viết hợp đồng `Vendor` như một "máy bán hàng tự động": gửi ETH để mua token với giá cố định
  (1 ETH = 100 GLD) và bán token lại cho Vendor để nhận ETH.
- Ba ý chính: chuẩn ERC-20, mẫu `approve` + `transferFrom` (hợp đồng gọi hợp đồng), phân quyền bằng `Ownable`.
- Checkpoint 1–4 là code (đã có test); Checkpoint 5–7 là deploy Sepolia, đưa frontend lên Vercel, verify và nộp.

## 2. YourToken.sol

- Kế thừa `ERC20` của OpenZeppelin nên có sẵn `transfer`, `approve`, `transferFrom`, `balanceOf`, `allowance`, `totalSupply`.
- Constructor gọi `_mint(msg.sender, 1000 ether)`: token có 18 chữ số thập phân (giống wei),
  nên `1000 ether` = 1000 * 10^18 đơn vị nhỏ nhất = đúng 1000 GLD.
- Không có hàm mint công khai → tổng cung cố định, không ai in thêm được (ai cũng kiểm tra được khi source đã verify).

## 3. Vendor.sol

- `tokensPerEth = 100` (constant). ETH và GLD đều 18 decimals nên tính thẳng trên đơn vị nhỏ nhất: 1 wei → 100 đơn vị token.
- `yourToken` (immutable): địa chỉ token, gán một lần trong constructor. `Ownable(msg.sender)` → người deploy là owner.
- Custom errors (rẻ gas hơn `require("...")`, test kiểm tra đúng tên và tham số): `InvalidEthAmount`,
  `InsufficientVendorTokenBalance(available, required)`, `EthTransferFailed(to, amount)`, `InvalidTokenAmount`,
  `InsufficientVendorEthBalance(available, required)`.
- Events cho frontend/explorer: `BuyTokens(buyer, amountOfETH, amountOfTokens)`, `SellTokens(seller, amountOfTokens, amountOfETH)`.

### buyTokens() – payable

1. `msg.value == 0` → revert `InvalidEthAmount`.
2. `amountOfTokens = msg.value * tokensPerEth` (0.1 ETH → 10 GLD).
3. Vendor không đủ token (`yourToken.balanceOf(address(this))`) → revert `InsufficientVendorTokenBalance`.
4. `yourToken.transfer(msg.sender, amountOfTokens)`: Vendor gửi token của chính nó nên dùng `transfer`
   (ERC20 của OpenZeppelin tự revert khi lỗi).
5. Emit `BuyTokens`. Số ETH người mua gửi nằm lại trong Vendor.

### withdraw() – onlyOwner

- `onlyOwner` chặn người khác (revert `OwnableUnauthorizedAccount`).
- Gửi toàn bộ `address(this).balance` cho `owner()` bằng `call{value: amount}("")`;
  thất bại → revert `EthTransferFailed(owner, amount)`.
- Dùng `call` thay vì `transfer()` vì `transfer()` chỉ chuyển 2300 gas, ví là hợp đồng (multisig...) có thể nhận thất bại.

### sellTokens(amount)

1. `amount == 0` → revert `InvalidTokenAmount`.
2. `amountOfETH = amount / tokensPerEth` (10 GLD → 0.1 ETH), phép chia nguyên làm tròn xuống.
3. Vendor không đủ ETH → revert `InsufficientVendorEthBalance`.
4. `yourToken.transferFrom(msg.sender, address(this), amount)`: Vendor kéo token của người bán;
   chỉ thành công nếu người bán đã `approve` cho Vendor ít nhất `amount`.
5. Trả ETH bằng `call` (lỗi → `EthTransferFailed`), rồi emit `SellTokens`.

## 4. Ý tưởng bảo mật chính

- **approve → transferFrom (pull pattern)**: hợp đồng không thể tự lấy token của ai. Người dùng ký 2 giao dịch:
  `approve(vendor, amount)` chỉ ghi `allowance[user][vendor] = amount` (chưa chuyển gì), sau đó `sellTokens(amount)`
  để Vendor dùng đúng quyền đó. Nên approve đúng số cần bán (thu hồi bằng `approve(vendor, 0)`).
- **Phân quyền**: chỉ owner rút được ETH. Đây cũng là điểm phải tin owner: owner rút hết ETH thì Vendor
  không còn tiền mua lại token (side quest: có nên bỏ `withdraw` để giữ thanh khoản?).
- **Kiểm tra trước, tương tác sau**: kiểm tra đầu vào và số dư trước; kéo token trước rồi mới trả ETH,
  nên mỗi lần trả ETH đều đã nhận đủ token. Kẻ gian re-enter từ `receive()` vẫn phải nộp thêm token,
  không rút được ETH "miễn phí".
- **Không bỏ qua lỗi im lặng**: kết quả `call` luôn được kiểm tra, lỗi thì revert cả giao dịch.
- **Vendor không có `receive()`**: ETH chỉ vào qua `buyTokens`; test Checkpoint 3 dựa vào điều này
  (owner là chính Vendor thì `withdraw` phải revert `EthTransferFailed`).
- **Nguồn cung cố định + verify source code**: người dùng tin vào code công khai, không cần tin người tạo.

## 5. Deploy script và frontend

- `deploy/00_deploy_your_token.ts`: deploy `YourToken`, 1000 GLD về deployer.
- `deploy/01_deploy_vendor.ts` (`SEND_TOKENS_TO_VENDOR = true`): deploy `Vendor`, chuyển 1000 GLD cho Vendor,
  rồi `transferOwnership` cho ví dùng ở frontend.
  - Ví đó lấy từ biến môi trường `OWNER_ADDRESS` (ví dụ dòng `OWNER_ADDRESS=0x...` trong `packages/hardhat/.env`);
    không đặt thì owner vẫn là deployer. Địa chỉ sai định dạng → script dừng và báo lỗi.
  - Script đọc số dư token của Vendor và `owner()` trước khi làm, nên chạy lại `yarn deploy` không bị lỗi.
- `packages/nextjs/app/token-vendor/page.tsx`: bật Vendor Balances, Buy Tokens (hiện trước số ETH phải trả),
  Sell Tokens (bấm Approve rồi Sell, hiện trước số ETH nhận về).
- `packages/nextjs/app/events/page.tsx`: bật bảng SellTokens Events.

## 6. Chạy test và kiểm tra

```sh
yarn test                        # 13 test cho Checkpoint 1-4
yarn test --grep "Checkpoint2"   # chỉ chạy một checkpoint (1, 2, 3 hoặc 4)
yarn hardhat:check-types
yarn next:check-types
yarn lint
```

Chạy thử local: đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` thành `[chains.hardhat]` (repo đang để Sepolia), rồi
terminal 1 `yarn chain`, terminal 2 `yarn deploy --reset`, terminal 3 `yarn start`, mở http://localhost:3000.
Muốn ví burner trên web là owner: đặt `OWNER_ADDRESS` = địa chỉ ví đó trong `packages/hardhat/.env` rồi deploy lại.
Khi nộp bài (README Checkpoint 7): dùng URL Sepolia Etherscan của hợp đồng **Vendor**.

## 7. Câu hỏi có thể gặp

- Vì sao 0.1 ETH mua được 10 GLD? 0.1 * 10^18 wei * 100 = 10 * 10^18 đơn vị = 10 GLD.
- Vì sao phải approve trước khi bán? `transferFrom` chỉ chuyển được trong giới hạn allowance người dùng đã cấp.
- Vendor hết ETH thì sao? `sellTokens` revert `InsufficientVendorEthBalance`, cả giao dịch hoàn tác nên người bán không mất token.
- Bán dưới 100 đơn vị nhỏ nhất? Nhận 0 ETH do làm tròn xuống; frontend chỉ nhập số token nguyên (nhân 10^18) nên không xảy ra.
- `buyTokens` dùng `transfer`, `sellTokens` dùng `transferFrom`: Vendor gửi token của mình khi bán ra,
  nhưng phải kéo token của người khác khi mua lại.
