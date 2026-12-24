# Challenge 5 - Oracles (SpeedRunEthereum): ghi chú

## 1. Challenge yêu cầu gì?

Smart contract không tự đọc được dữ liệu ngoài chuỗi (giá ETH, kết quả một sự kiện...).
**Oracle** là cầu nối đưa dữ liệu đó lên chuỗi. Challenge cài đặt 3 kiểu oracle:

| Checkpoint | Contract | Ý tưởng |
|---|---|---|
| 1 | `WhitelistOracle` | Owner chọn danh sách nguồn tin cậy, lấy **trung vị** của các giá còn mới |
| 2 | `StakingOracle` | Ai cũng tham gia được nếu **stake** token ORA; báo sai bị **slash**, lười bị phạt |
| 4-6 | `OptimisticOracle` | Câu hỏi đúng/sai; mặc định tin đề xuất, chỉ xử lý khi có **tranh chấp** (giống UMA) |

Contract có sẵn, không sửa: `SimpleOracle`, `ORA` (OracleToken), `Decider`, `StatisticsUtils` (sort + median).
Checkpoint 3, 7, 11 là lý thuyết. Checkpoint 8-10: deploy Sepolia, đưa frontend lên Vercel, verify,
rồi nộp link Sepolia Etherscan của contract **OptimisticOracle**.

## 2. WhitelistOracle (Checkpoint 1)

- `addOracle(_owner)`: factory pattern, `new SimpleOracle(_owner)`, push vào mảng `oracles`, emit `OracleAdded`.
- `removeOracle(index)`: `index >= length` thì `IndexOutOfBounds`. **Swap-and-pop**: chép phần tử cuối
  vào chỗ bị xóa rồi `pop()`, chi phí O(1) thay vì O(n) (không giữ thứ tự).
- `getPrice()`: duyệt các oracle, chỉ lấy giá **mới** (`block.timestamp - timestamp < 24 giây`), chép sang
  mảng đúng kích thước, `sort()` rồi `getMedian()`. Không có oracle hoặc tất cả đều cũ: `NoOraclesAvailable`.
- `getActiveOracleNodes()`: giống trên nhưng trả về địa chỉ các oracle còn mới.
- Vì sao dùng **trung vị** thay vì trung bình? Một nguồn báo giá cực đoan không kéo lệch được trung vị.
- Điểm yếu: phải tin owner và từng nhà cung cấp dữ liệu (tập trung, có thể thông đồng).
- Mã mẫu của đề để dòng kiểm tra trong `onlyOwner` ở dạng chú thích cho dễ thử, nên bản đã deploy cho ai cũng
  thêm/xóa oracle được; dùng thật thì phải bật lại.

## 3. StakingOracle (Checkpoint 2)

Thời gian chia thành **bucket** 24 block: `getCurrentBucketNumber() = block.number / 24 + 1`.

- `registerNode(amount)`: cần `amount >= 100 ORA` và chưa đăng ký; kéo token bằng `transferFrom`
  (người dùng phải `approve` trước); lưu `OracleNode` (`firstBucket` = bucket hiện tại, `active = true`).
- `addStake(amount)`: node đang hoạt động nạp thêm ORA (`amount > 0`).
- `getEffectiveStake(node)`: stake sau phạt "lười": mỗi bucket **đã kết thúc** kể từ lúc đăng ký mà
  không báo giá thì trừ 1 ORA (không âm). Lần báo trong bucket hiện tại chưa được tính vì bucket chưa xong.
- `reportPrice(price)`: `price > 0`, effective stake >= 100 ORA, mỗi bucket chỉ báo 1 lần. Push `reporter`
  và `price` vào **cùng một chỉ số** (slash dựa vào chỉ số này).
- `claimReward()`: thưởng 1 ORA cho mỗi lần báo chưa nhận; cập nhật `claimedReportCount` **trước** khi
  `mint` (không nhận 2 lần).
- `recordBucketMedian(b)`: chỉ cho bucket đã qua, chỉ ghi 1 lần; sort **bản sao trong memory** để thứ tự
  trong storage không đổi.
- `getLatestPrice()` / `getPastPrice(b)`: median đã ghi của bucket trước / bucket `b`; chưa ghi thì
  `MedianNotRecorded`.
- `getSlashedStatus(node, b)`: giá node đã báo trong bucket `b` và đã bị slash hay chưa.
- `_checkPriceDeviated`: độ lệch tính bằng basis point `|giá - median| * 10000 / median`; bị coi là sai
  khi **> 1000 bps (10%)**, lệch đúng 10% vẫn hợp lệ.
- `getOutlierNodes(b)`: các node lệch > 10% trong bucket `b` (bỏ qua node đã bị slash), mảng đúng kích thước.
- `slashNode(node, b, reportIndex, nodeIndex)`: ai cũng gọi được. Kiểm tra: node active, bucket đã qua,
  median đã ghi, chưa bị slash, `reportIndex` khớp địa chỉ, giá lệch > 10%. Trừ tối đa 100 ORA, người slash
  nhận 10% số bị trừ, stake về 0 thì xóa node (lúc đó `nodeIndex` mới được kiểm tra). Chỉ số được tìm off-chain
  nên on-chain không cần vòng lặp.
- `exitNode(index)`: phải chờ `WAITING_PERIOD = 2` bucket sau lần báo cuối (để còn kịp bị slash nếu báo
  sai); tính effective stake **trước** khi xóa node (node đã xóa có effective stake = 0), rồi trả token.
- `_removeNode`: swap-and-pop trên `nodeAddresses` và đặt `active = false`.

## 4. OptimisticOracle (Checkpoint 4-6)

Vai trò: **asserter** (đặt câu hỏi + reward), **proposer** (đề xuất đáp án + bond), **disputer** (phản đối
+ bond), **decider** (phân xử). Bond = 2 x reward.

- `assertEvent(desc, start, end)`: reward > 0; `start = 0` nghĩa là bây giờ, `end = 0` nghĩa là
  `start + 3 phút`; start không ở quá khứ, cửa sổ >= 3 phút. Lưu assertion với id `nextAssertionId++`.
- `proposeOutcome(id, outcome)`: assertion tồn tại, chưa có đề xuất, đang trong `[start, end]`, gửi đúng
  bond. Sau đó `endTime = now + DISPUTE_WINDOW` (3 phút để phản đối).
- `disputeOutcome(id)`: đã có đề xuất, chưa bị phản đối, còn trong cửa sổ tranh chấp, gửi đúng bond.
- `claimUndisputedReward(id)`: hết cửa sổ tranh chấp mà không ai phản đối: proposer nhận reward + bond.
- `settleAssertion(id, outcome)`: chỉ `decider` gọi; winner = proposer nếu đề xuất đúng, ngược lại disputer.
- `claimDisputedReward(id)`: sau khi phân xử: decider nhận bond của bên thua, winner nhận reward + bond.
- `claimRefund(id)`: hết hạn mà không ai đề xuất: asserter nhận lại reward.
- `getState(id)`: Invalid / Asserted / Proposed / Disputed / Settled / Expired, suy ra từ các trường đã
  được gán (proposer, disputer, winner) và thời gian hiện tại so với `endTime`.
- `getResolution(id)`: chưa có đề xuất thì `NotProposedAssertion`; không tranh chấp thì trả
  `proposedOutcome` sau cửa sổ tranh chấp; có tranh chấp thì trả `resolvedOutcome` (chưa phân xử: `AwaitingDecider`).

Dòng tiền khi có tranh chấp: contract giữ R + 2R + 2R = 5R, trả winner 3R và decider 2R.

## 5. Ý tưởng bảo mật chính

1. **Không tin một nguồn duy nhất**: whitelist dùng trung vị và loại dữ liệu cũ hơn 24 giây.
2. **Khuyến khích kinh tế**: báo sai bị slash, lười bị phạt, người phát hiện được thưởng; muốn thao túng
   giá phải nắm đa số node báo giá trong bucket (mỗi node một phiếu, stake ít nhất 100 ORA) và chịu rủi ro mất stake.
3. **Optimistic**: bond = 2 x reward nên nói dối lỗ nhiều hơn được; ai biết sự thật đều có động lực dispute.
4. **Checks-Effects-Interactions**: đặt `claimed` / `claimedReportCount` trước khi chuyển ETH/token, chống
   reentrancy và nhận thưởng 2 lần; luôn kiểm tra kết quả `call`/`transfer` (`TransferFailed`).
5. **Khoảng chờ** (waiting period, dispute window) để kịp phát hiện và trừng phạt hành vi sai.
6. Điểm yếu còn lại: owner của whitelist (và `onlyOwner` đang tắt); decider là mắt xích yếu nhất (contract `Decider` mẫu cho phép
   bất kỳ ai gọi `settleDispute`, chỉ để demo).

Khác biệt nhỏ so với lời giải mẫu trong README (đều để code rõ ràng, an toàn hơn):
`getPrice` báo `NoOraclesAvailable` khi mọi giá đều cũ (mẫu thì lỗi `EmptyArray` của thư viện); hàm phụ
`_isFresh`; `slashNode` từ chối cả bucket tương lai (`>=`); `claimRefund` báo `AssertionNotFound` cho id
không tồn tại; `getLatestPrice` gọi lại `getPastPrice`.

## 6. Chạy test

```sh
cd challenge-5-oracles
yarn test                        # chạy toàn bộ 81 test
yarn test --grep "Checkpoint1"   # Whitelist
yarn test --grep "Checkpoint2"   # Staking
yarn test --grep "Checkpoint4"   # Optimistic (tương tự Checkpoint5, Checkpoint6)
```

Test chạy trên mạng Hardhat trong tiến trình, không cần `yarn chain`.

## 7. Deploy và nộp bài

1. `yarn generate` (hoặc `yarn account:import`), nạp Sepolia ETH cho deployer, kiểm tra bằng `yarn account`.
2. `yarn deploy --network sepolia`: deploy WhitelistOracle, ORA, StakingOracle, OptimisticOracle, Decider.
3. `packages/nextjs/scaffold.config.ts`: `targetNetworks: [chains.sepolia]`, rồi `yarn vercel`.
4. `yarn verify --network sepolia`, nộp link Sepolia Etherscan của **OptimisticOracle** trên speedrunethereum.com.
