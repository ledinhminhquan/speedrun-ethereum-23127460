# Challenge 4 – ⚖️ Build a DEX: ghi chú

## 1. Đề bài yêu cầu gì?
- Viết một sàn phi tập trung (DEX) kiểu **AMM** (Automated Market Maker) giống Uniswap v2 để đổi **ETH ↔ $BAL**
  (`Balloons` là token ERC20, mint sẵn 1000 BAL cho deployer).
- Hợp đồng giữ **dự trữ** (reserve) của cả hai tài sản. Giá không đến từ sổ lệnh mà từ công thức tích hằng số
  **`x * y = k`** (x = dự trữ ETH, y = dự trữ BAL).
- Ai cũng có thể **nạp thanh khoản** (ETH + BAL đúng tỉ lệ) để nhận "share" 💦, và **rút** lại phần của mình.
- **Phí 0.3%** của mỗi lần swap ở lại pool ⇒ người cấp thanh khoản (LP) hưởng phí.
- Checkpoint 2 = `init` + `getLiquidity`, 3 = `price`, 4 = `ethToToken` / `tokenToEth`, 5 = `deposit` / `withdraw`.

File đã sửa: `packages/hardhat/contracts/DEX.sol` và `packages/hardhat/deploy/00_deploy_dex.ts`.
Frontend (`/dex`, `/events`) có sẵn trong challenge; hợp đồng chỉ cần đúng tên hàm, tên event và tên tham số.

## 2. Trạng thái của hợp đồng
- `token`: hợp đồng Balloons (immutable, gán trong constructor).
- `totalLiquidity`: tổng số share đang tồn tại; `liquidity[addr]`: số share của từng LP.
- Dự trữ không lưu biến riêng: ETH = `address(this).balance`, BAL = `token.balanceOf(address(this))`.

## 3. Từng hàm
**`init(tokens)`** – khởi tạo pool lần đầu (payable).
- Chỉ chạy khi `totalLiquidity == 0`, ngược lại revert `DexAlreadyInitialized`; ETH hoặc tokens bằng 0 bị từ chối.
- `totalLiquidity = address(this).balance` (ETH gửi kèm đã nằm trong balance khi hàm chạy); người gọi nhận 100% share.
- Kéo `tokens` BAL bằng `transferFrom` ⇒ phải gọi `approve(DEX, tokens)` trên Balloons trước.

**`price(xInput, xReserves, yReserves)`** – công thức giá (pure).
- Từ `(x + dx)(y - dy) = x·y` ⇒ `dy = y·dx / (x + dx)`, với `dx` là input đã trừ phí 0.3%.
- Solidity không có số thực ⇒ nhân 997 rồi chia 1000, luôn **nhân trước, chia sau**:
  `yOutput = (xInput·997·yReserves) / (xReserves·1000 + xInput·997)`.
- Ví dụ (đã chạy thử): pool 1tr/1tr, vào 1.000 → ra 996; pool 1tr BAL / 5tr ETH, vào 1.000 BAL → 4.980 ETH,
  vào 100.000 BAL → chỉ 453.305 ETH (thay vì ~498.000): giao dịch càng lớn so với pool thì **trượt giá** càng nhiều.

**`getLiquidity(lp)`** – trả về `liquidity[lp]` (frontend và autograder đều dùng).

**`ethToToken()`** – đổi ETH lấy BAL (payable).
- `msg.value == 0` ⇒ revert `InvalidEthAmount`.
- Dự trữ ETH **trước** swap = `address(this).balance - msg.value` (ETH đã vào hợp đồng trước khi code chạy).
- `tokenOutput = price(msg.value, ethReserve, tokenReserve)`, chuyển BAL cho người gọi, emit `EthToTokenSwap`.

**`tokenToEth(tokenInput)`** – đổi BAL lấy ETH.
- Kiểm tra `tokenInput > 0`, số dư (`InsufficientTokenBalance`) và allowance (`InsufficientTokenAllowance`).
- Tính `ethOutput = price(tokenInput, tokenReserve, ethReserve)` **trước** khi kéo token vào.
- Kéo BAL bằng `transferFrom`, sau đó mới gửi ETH bằng `call` (kiểm tra kết quả, lỗi `EthTransferFailed`),
  emit `TokenToEthSwap`.

**`deposit()`** – nạp thêm thanh khoản (payable).
- BAL cần nạp giữ nguyên tỉ lệ pool: `tokensDeposited = msg.value·tokenReserve / ethReserve + 1`
  (`+1` wei vì phép chia nguyên làm tròn xuống; cộng 1 = làm tròn lên, có lợi cho pool).
- Share mới tỉ lệ với phần ETH góp thêm: `liquidityMinted = msg.value·totalLiquidity / ethReserve`.
- Cộng share cho người gọi và cho `totalLiquidity`, kéo BAL, emit `LiquidityProvided`.

**`withdraw(amount)`** – rút thanh khoản.
- Không đủ share ⇒ revert `InsufficientLiquidity(available, required)`.
- Nhận đúng tỉ lệ `amount / totalLiquidity` của mỗi dự trữ: `ethAmount = amount·ethReserve / totalLiquidity`,
  `tokenAmount = amount·tokenReserve / totalLiquidity` (làm tròn xuống, có lợi cho pool).
- Trừ share trước, chuyển BAL, **gửi ETH sau cùng**, emit `LiquidityRemoved`.

## 4. Ý tưởng bảo mật chính
1. **Checks → Effects → Interactions, ETH luôn gửi sau cùng.** `call` gửi ETH sẽ chạy code của người nhận
   (`receive`/`fallback`), và người nhận có thể **gọi lại DEX (reentrancy)**. Vì vậy mọi kiểm tra và cập nhật state
   làm trước, token chuyển trước, ETH gửi cuối ⇒ nếu bị gọi lại thì pool đã ở trạng thái cuối, nhất quán.
2. **Khác lời giải mẫu trong README:** README gửi ETH **trước** token trong `withdraw`. Khi đó, lúc đang nhận ETH,
   kẻ tấn công thấy pool đã mất ETH nhưng **vẫn còn đủ BAL** ⇒ BAL rẻ bất thường. Đã kiểm chứng bằng một hợp đồng
   tấn công tạm (không để lại trong repo): pool 10 ETH / 10 BAL, kẻ tấn công giữ 50% share, rút hết rồi gọi lại
   `ethToToken` với 5 ETH vừa nhận:
   - thứ tự README: pool còn 10 ETH / **0,0075 BAL**, kẻ tấn công nhận 9,99 BAL ⇒ LP còn lại gần như mất hết BAL;
   - thứ tự trong bài: pool còn 10 ETH / **2,50 BAL**, kẻ tấn công nhận 7,50 BAL (đúng giá, trả trượt giá cho pool).
   Chỉ cần đúng thứ tự là chặn được, không cần thêm thư viện (có thể thêm `ReentrancyGuard` của OpenZeppelin nếu muốn).
3. **Tính dự trữ trước khi cộng input** (`balance - msg.value`), nếu không thì giá và số share đều sai.
4. **`init` chỉ chạy một lần**, đầu vào bằng 0 bị từ chối bằng **custom error** (rẻ gas hơn chuỗi `require`,
   mang tham số giúp debug, ví dụ `InsufficientTokenBalance(available, required)`).
5. **`approve` + `transferFrom`:** DEX chỉ kéo được số token người dùng đã cho phép, và chỉ kéo từ chính `msg.sender`.
6. **Làm tròn luôn có lợi cho pool;** phí 0.3% ở lại pool ⇒ `k` tăng sau mỗi swap ⇒ share của LP tăng giá trị.

**Hạn chế (Checkpoint 9):** swap không có tham số "nhận tối thiểu" (`minOut`) ⇒ có thể bị **sandwich attack (MEV)**:
kẻ tấn công thấy giao dịch trong mempool, mua trước để đẩy giá, rồi bán ngay sau. Cách sửa: thêm `minOut` và revert
nếu output < `minOut` (chấp nhận trượt giá vài %). Bài không thêm vì test và frontend cố định chữ ký hàm.
Ngoài ra không nên dùng giá tức thời của pool làm oracle (có thể bị thao túng ngay trong một giao dịch).

## 5. Script deploy (`00_deploy_dex.ts`)
1. Deploy `Balloons`, rồi `DEX(địa chỉ Balloons)`.
2. Nếu DEX đã có thanh khoản (chạy `yarn deploy` lần nữa) thì bỏ qua bước 3–4, vì `init` chỉ chạy được một lần.
3. Checkpoint 2: chuyển 10 BAL cho địa chỉ frontend = `OWNER_ADDRESS` (nếu không đặt thì dùng địa chỉ deployer).
4. Checkpoint 3: `approve` rồi `init` với `DEX_INIT_AMOUNT` ETH + cùng số BAL (mặc định 5 ⇒ giá đầu 1 BAL = 1 ETH).

Hai biến này đặt trong `packages/hardhat/.env`. Trên Sepolia nên đặt `DEX_INIT_AMOUNT` nhỏ (vd. `0.01`) vì faucet cho ít ETH;
giá chỉ phụ thuộc **tỉ lệ** hai dự trữ nên pool nhỏ vẫn hoạt động y hệt (chỉ trượt giá nhiều hơn).

## 6. Chạy test và thử
```sh
yarn test                        # 12 test chính thức (Checkpoint 2 → 5), tất cả pass
yarn test --grep "Checkpoint4"   # chạy riêng một checkpoint
```
- Chạy local: đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` thành `[chains.hardhat]` (repo đang để Sepolia), rồi
  `yarn chain` (terminal 1), `yarn deploy` (terminal 2), `yarn start` (terminal 3), mở http://localhost:3000/dex.
- Muốn ví burner trên trình duyệt có BAL: đặt `OWNER_ADDRESS` = địa chỉ ví đó rồi chạy `yarn deploy --reset`.
- Nhớ `approve` DEX trong khung Balloons trước khi `tokenToETH` hoặc `Deposit`; lịch sử giao dịch xem ở tab Events.
