# Challenge 1 – Crowdfunding (SpeedRunEthereum): ghi chú

## 1. Đề bài yêu cầu gì
- Viết contract `CrowdFund.sol` gom ETH từ nhiều người qua hàm `contribute()` và lưu số tiền mỗi người góp.
- Sau `deadline`, bất kỳ ai cũng gọi được `execute()`:
  - Nếu contract có **>= 1 ether** (`threshold`) → chuyển toàn bộ ETH sang contract `FundingRecipient` (gọi `complete()`).
  - Nếu chưa đủ → bật `openToWithdraw = true`, mỗi người tự `withdraw()` lấy lại đúng số tiền mình góp.
- Ý nghĩa: người góp chỉ cần tin **code**, không cần tin nhau hay một bên trung gian (như Kickstarter).
- Các checkpoint:
  - CP1: mapping `balances`, event `Contribution(address, uint256)`, hàm `contribute()`.
  - CP2: biến `openToWithdraw`, lỗi `NotOpenToWithdraw`, `WithdrawTransferFailed`, hàm `withdraw()`.
  - CP3: `deadline` (+30 giây), hằng `threshold = 1 ether`, lỗi `TooEarly`, hàm `execute()` và `timeLeft()`.
  - CP4: hàm đặc biệt `receive()` gọi `contribute()`.
  - Side quest "It's a trap!": modifier `notCompleted` + lỗi `AlreadyCompleted()` (đã làm).
  - CP5–7: deploy Sepolia, đưa frontend lên Vercel, verify trên Etherscan (đã làm, xem mục 9).
- Không sửa `FundingRecipient.sol` và không đổi phiên bản Solidity `0.8.20` (ảnh hưởng autograder).

## 2. Biến trạng thái
- `fundingRecipient`: contract nhận tiền, địa chỉ truyền vào constructor (deploy `FundingRecipient` trước).
- `balances` (`mapping(address => uint256)`): ai đã góp bao nhiêu wei, dùng để hoàn tiền. Mặc định mọi key = 0.
- `openToWithdraw` (bool, mặc định `false`): chỉ thành `true` khi gây quỹ thất bại.
- `deadline = block.timestamp + 2 hours`: tính **một lần** lúc deploy. Đề gốc để 30 giây cho chạy local;
  Checkpoint 5 khuyên tăng lên khi đưa lên mạng thử, và 13 test vẫn đạt với 2 giờ.
- `threshold = 1 ether` là `constant`: compiler nhúng thẳng giá trị vào bytecode, không tốn ô storage.

## 3. Các hàm (mỗi hàm vài dòng)
**`contribute()`** – `public payable notCompleted`
- `balances[msg.sender] += msg.value;` → dùng `+=` để **cộng dồn** (góp 0.5 rồi 0.3 thì số dư là 0.8).
- `emit Contribution(msg.sender, msg.value);` → frontend (tab *Contributions*) đọc event này.
- Tham số event không đặt tên nên trang `contributions/page.tsx` đọc theo chỉ số `args[0]`, `args[1]`.

**`withdraw()`** – theo mẫu **Checks-Effects-Interactions**
- Check: `if (!openToWithdraw) revert NotOpenToWithdraw();`
- Effect: lưu `balances[msg.sender]` vào biến tạm rồi đặt về `0` **trước** khi gửi tiền.
- Interaction: `msg.sender.call{ value: balance }("")`; nếu thất bại → `revert WithdrawTransferFailed(to, amount)`
  (revert hủy cả giao dịch nên số dư được khôi phục, không ai mất tiền).
- Rút lần 2: số dư đã là 0 nên chỉ gửi 0 wei → không rút được nhiều hơn số đã góp.

**`execute()`** – chuyển trạng thái sau deadline
- `if (block.timestamp <= deadline) revert TooEarly(deadline, block.timestamp);`
- `address(this).balance >= threshold` → `fundingRecipient.complete{ value: address(this).balance }();`
  (FundingRecipient đặt `completed = true` và giữ số ETH đó).
- Ngược lại → `openToWithdraw = true`.
- Vì sao cần hàm này? Smart contract **không tự chạy theo thời gian** (không có cron); phải có ai đó gửi giao dịch.

**`receive()`** – `external payable`
- Chạy khi có người gửi ETH thẳng vào địa chỉ contract mà không gọi hàm nào (ví dụ nút "Send" của ví).
- Chỉ gọi `contribute()` → khoản tiền vẫn được ghi vào `balances` và phát event, người dùng không bị "mất dấu" tiền.

**`timeLeft()`** – `view`
- `return deadline > block.timestamp ? deadline - block.timestamp : 0;`
- Phải so sánh trước khi trừ: từ Solidity 0.8 phép trừ ra số âm sẽ **revert (underflow)**.

**`modifier notCompleted`** (side quest)
- `if (fundingRecipient.completed()) revert AlreadyCompleted(); _;` – gắn vào `contribute`, `withdraw`, `execute`.
- Nếu không có: sau khi đã chuyển tiền, ETH gửi thêm vào sẽ nằm lại trong contract (README gọi là bị **kẹt**);
  muốn lấy lại phải có người gọi `execute()` lần 2 để mở rút tiền, và lúc đó người góp cũ (số dư vẫn còn ghi
  trong `balances`) có thể rút mất tiền của người góp muộn.

**Custom error** (`error X(...)` + `revert X(...)`) rẻ gas hơn `require(cond, "chuỗi")` vì không lưu chuỗi,
lại có thể kèm tham số (ví dụ `TooEarly(deadline, currentTimestamp)`) để dễ debug.

## 4. Máy trạng thái
```
[Đang gây quỹ] --(hết deadline, ai đó gọi execute)--> [Thành công]: balance >= 1 ETH → tiền sang FundingRecipient
                                                  \--> [Thất bại]:   balance <  1 ETH → openToWithdraw = true
```

## 5. Ý tưởng bảo mật chính
1. **Checks-Effects-Interactions / chống reentrancy**: đặt số dư về 0 trước khi gửi ETH. Nếu gửi trước, một
   contract tấn công có thể gọi lại `withdraw()` trong `receive()` của nó và rút nhiều lần (kiểu vụ The DAO 2016).
2. Mỗi người chỉ rút được **đúng phần của mình** (tra theo `msg.sender`), không có admin/owner nào rút hộ được.
3. Gửi ETH bằng `call` và **kiểm tra `success`** (thay vì `transfer`/`send` chỉ có 2300 gas, dễ hỏng với ví contract).
4. Modifier `notCompleted` khóa contract sau khi thành công → không còn tiền bị kẹt.

## 6. Side quest – câu hỏi gợi mở
- *`execute()` gọi nhiều lần được không?* Sau khi thành công: không (bị `notCompleted` chặn). Sau khi thất bại:
  gọi lại chỉ đặt `openToWithdraw = true` lần nữa (vô hại); nếu sau đó có người góp thêm cho đủ 1 ETH thì
  `execute()` sẽ chuyển tiền đi – có thể cải tiến bằng biến `executed`, đề không bắt buộc.
- *Góp/rút sau deadline?* `contribute()` không kiểm tra deadline nên vẫn góp được; khi đang mở rút tiền thì người
  góp muộn vẫn rút lại đúng phần mình → không ai mất tiền, nhưng nếu muốn chặt chẽ có thể chặn góp sau deadline.

## 7. Chạy test
```bash
cd challenge-1-crowdfunding
yarn test                        # chạy 13 test chính thức (packages/hardhat/test/CrowdFund.ts)
yarn test --grep "Checkpoint3"   # chạy riêng từng checkpoint: Checkpoint1 .. Checkpoint4
```
- Test chạy trên mạng Hardhat **trong bộ nhớ** (không cần `yarn chain`). Kết quả: **13 passing**.
- Test "tua" thời gian bằng `evm_increaseTime` (5 giây cho `timeLeft`, 72 giờ để vượt deadline); test CP2 dùng
  `hardhat_setStorageAt` để bật `openToWithdraw` vì ở CP2 chưa có `execute()`.

## 8. Chạy giao diện local (tùy chọn)
- Đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` thành `[chains.hardhat]` (repo đang để Sepolia), rồi mở 3 terminal:
  `yarn chain` → `yarn deploy` → `yarn start`, mở http://localhost:3000
  (tab **Crowdfund**: thời gian còn lại, số đã góp, nút Execute/Withdraw/Contribute 0.5 ETH; tab **Contributions**: danh sách event).
- `yarn deploy --reset` để deploy lại từ đầu (đặt lại đồng hồ 2 giờ).

## 9. Deploy và nộp bài
- `yarn generate` → nạp Sepolia ETH → `yarn deploy --network sepolia` (deploy `FundingRecipient` rồi `CrowdFund`).
- `packages/nextjs/scaffold.config.ts`: `targetNetworks: [chains.sepolia]` → `yarn vercel`.
- `yarn verify --network sepolia`, rồi nộp **URL Etherscan (Sepolia) của contract `CrowdFund`** trên speedrunethereum.com.
