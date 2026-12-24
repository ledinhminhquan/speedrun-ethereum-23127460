# Challenge 3 - Dice Game: ghi chú

Sinh viên: Lê Đình Minh Quân - 23127460 - môn Blockchain và ứng dụng (HCMUS)

## 1. Đề bài yêu cầu gì?

- `DiceGame.sol` (KHÔNG được sửa) là trò tung xúc xắc. Mỗi lần gọi `rollTheDice()` phải gửi >= 0.002 ETH.
  Kết quả `roll` là số 0..15 (giao diện hiển thị hệ hex 0..F, A..F = 10..15). Nếu `roll` là 0, 1, 2, 3, 4 hoặc 5
  thì người gọi thắng toàn bộ `prize`.
- README của đề nói prize ban đầu là 10% số dư của DiceGame, nhưng script nạp ETH sau khi deploy nên prize bắt đầu
  từ 0. Mỗi lần tung, 40% tiền cược (0.0008 ETH với mức cược 0.002 ETH) cộng vào prize, 60% ở lại hợp đồng.
  Khi có người thắng, prize đặt lại = 10% số dư mới.
- Nhiệm vụ: viết hợp đồng tấn công `RiggedRoll.sol` biết trước kết quả và chỉ tung khi chắc chắn thắng,
  sau đó cho owner rút tiền thắng về ví.

| Checkpoint | Nội dung | Trạng thái |
|---|---|---|
| 0 | Môi trường: `yarn chain`, `yarn deploy`, `yarn start` | xong |
| 1 | Đọc DiceGame, hiểu cách sinh số "ngẫu nhiên" | xong |
| 2 | `receive()`, lỗi `NotEnoughETH`, `NotWinningRoll`, hàm `riggedRoll()`, bỏ comment deploy script | xong |
| 3 | Lỗi `InsufficientBalance`, hàm `withdraw()` có `onlyOwner`, owner = ví dùng trên frontend | xong |
| Side quest | Bỏ comment nút "Rigged Roll!" trong `packages/nextjs/app/dice/page.tsx` | xong |
| 4-6 | Deploy Sepolia, Vercel, verify Etherscan, nộp bài | xong |

## 2. DiceGame sinh "số ngẫu nhiên" như thế nào?

```solidity
bytes32 prevHash = blockhash(block.number - 1);                              // hash của block trước
bytes32 hash = keccak256(abi.encodePacked(prevHash, address(this), nonce));  // this = DiceGame
uint256 roll = uint256(hash) % 16;
```

Cả 3 đầu vào đều công khai: hash block trước, địa chỉ DiceGame, `nonce` (biến `public`, tăng 1 sau mỗi lần tung).
Vì vậy một hợp đồng khác chạy trong CÙNG giao dịch sẽ tính ra đúng con số đó trước khi gọi `rollTheDice()`.

## 3. RiggedRoll.sol - từng hàm

**`receive() external payable {}`**
- Cho phép nhận ETH không kèm data: tiền nạp từ faucet và tiền thưởng DiceGame gửi về.
- DiceGame trả thưởng bằng `msg.sender.call{value: amount}("")`, mà `msg.sender` chính là RiggedRoll.
  Nếu thiếu `receive()` thì lệnh gửi thất bại, `require(sent)` trong DiceGame revert, không bao giờ thắng được.

**`riggedRoll() external`**
1. Kiểm tra số dư >= `ROLL_PRICE` (0.002 ether). Nếu thiếu: `revert NotEnoughETH(required, available)`.
2. Tính lại roll giống hệt DiceGame: `blockhash(block.number - 1)`, `address(diceGame)` (KHÔNG phải
   `address(this)`, vì trong DiceGame `this` là DiceGame), `diceGame.nonce()`, rồi `% 16`.
3. Nếu roll > 5: `revert NotWinningRoll(roll)`. Cả giao dịch bị hoàn tác nên không mất 0.002 ETH, chỉ tốn gas.
4. Nếu roll <= 5: gọi `diceGame.rollTheDice{value: ROLL_PRICE}()`, chắc chắn thắng, prize chuyển về RiggedRoll.
- Vì sao dự đoán luôn đúng? `riggedRoll()` và `rollTheDice()` chạy trong cùng một transaction, tức cùng block,
  nên cùng `prevHash`; `nonce` được đọc ngay trước lúc gọi nên cũng trùng.
- `console.log` in "Rigged Roll prediction" để so với "Dice Game Roll" khi chạy test hoặc `yarn chain`.
- Không cần `onlyOwner` ở đây: ai gọi thì tiền thưởng vẫn về hợp đồng RiggedRoll, người ngoài chỉ tốn gas của họ.

**`withdraw(address _addr, uint256 _amount) external onlyOwner`**
- `onlyOwner` (kế thừa `Ownable` của OpenZeppelin): người khác gọi sẽ bị revert `OwnableUnauthorizedAccount`.
- Nếu `_amount` > số dư: `revert InsufficientBalance(requested, available)`.
- Gửi ETH bằng `call` và kiểm tra kết quả `require(sent, ...)` (không dùng `transfer` vì chỉ cho 2300 gas).

**Khác:** `diceGame` (biến public), `ROLL_PRICE` (hằng số 0.002 ether), `owner()` / `transferOwnership()` từ Ownable.
Custom error rẻ gas hơn chuỗi `require` và mang theo tham số (số tiền cần/có, roll dự đoán).

## 4. Deploy script

- `00_deploy_diceGame.ts` (sửa nhẹ): deploy DiceGame rồi nạp ETH theo biến `DICE_GAME_FUNDING` (mặc định 0.05,
  bản Sepolia dùng 0.005), chỉ nạp khi game chưa có tiền.
- `01_deploy_riggedRoll.ts` (đã sửa): deploy RiggedRoll với địa chỉ DiceGame, sau đó đặt owner:
  - owner = biến môi trường `OWNER_ADDRESS` nếu có (ghi `OWNER_ADDRESS=0x...` vào `packages/hardhat/.env`,
    là địa chỉ ví dùng trên frontend để gọi `withdraw`);
  - nếu không đặt `OWNER_ADDRESS` thì deployer vẫn là owner.
  - Script đọc `owner()` hiện tại, chỉ gọi `transferOwnership` khi khác, nên chạy lại `yarn deploy` không bị lỗi.

## 5. Ý tưởng bảo mật chính

- Blockchain là hệ thống tất định: mọi node phải tính ra cùng kết quả, nên "ngẫu nhiên" lấy từ `blockhash`,
  `block.timestamp`, `block.prevrandao`, `nonce`... đều đoán trước được bởi hợp đồng khác gọi trong cùng giao dịch,
  hoặc có thể bị validator tác động.
- Kẻ tấn công dùng `revert` như nút "hủy ván": chỉ chơi khi thắng, thua thì hoàn tác. Tỉ lệ thắng của RiggedRoll
  là 100% số lần thực sự tung, trong khi người chơi thường chỉ có 6/16 = 37.5%.
- Cách làm đúng: commit-reveal (khóa lựa chọn trước, tiết lộ sau), oracle VRF (ví dụ Chainlink VRF), hoặc dùng
  hash của block tương lai sau khi đã khóa cược.
- `blockhash(block.number)` của block hiện tại luôn = 0 và chỉ lấy được 256 block gần nhất, nên DiceGame dùng `block.number - 1`.
- Trên Sepolia, nếu giao dịch được đưa vào block khác với lúc frontend mô phỏng, roll có thể đổi và giao dịch
  revert `NotWinningRoll`: chỉ mất gas, không mất 0.002 ETH. Bấm lại là được.

## 6. Chạy test và chạy thử

```sh
cd challenge-3-dice-game
yarn test                        # toàn bộ test: 8 passing
yarn test --grep "Checkpoint2"   # riggedRoll + receive
yarn test --grep "Checkpoint3"   # withdraw
```

Test tự deploy DiceGame và RiggedRoll trên mạng Hardhat nội bộ, cho deployer tung xúc xắc cho tới khi block hash
cho roll <= 5 (hoặc > 5), rồi kiểm tra RiggedRoll có gọi `rollTheDice` (phát event `Roll`, `Winner`) hoặc revert
đúng lỗi. Checkpoint 3 kiểm tra rút tiền thành công và lỗi `InsufficientBalance` khi rút quá số dư.

Chạy giao diện local: đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` thành `[chains.hardhat]` (repo đang để Sepolia), rồi
terminal 1 `yarn chain`, terminal 2 `yarn deploy`, terminal 3 `yarn start`,
mở http://localhost:3000/dice. Nạp ETH cho RiggedRoll bằng nút Faucet (gửi tới địa chỉ RiggedRoll), bấm
"Rigged Roll!", rồi vào Debug Contracts gọi `withdraw(<ví nhận>, <số wei>)` bằng ví owner.

## 7. Nộp bài

1. `yarn generate` tạo ví deployer, nạp Sepolia ETH; đặt `OWNER_ADDRESS=<ví frontend>` trong `packages/hardhat/.env`.
2. `yarn deploy --network sepolia`, rồi `yarn verify --network sepolia`.
3. Đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` sang `chains.sepolia`, `yarn vercel` nếu cần.
4. Nộp URL Sepolia Etherscan của hợp đồng **RiggedRoll** đã verify trên speedrunethereum.com
   (autograder tải mã nguồn RiggedRoll theo địa chỉ đó và chạy lại các test ở trên).
