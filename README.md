# Speedrun Ethereum – Challenges #0–#5

**Lab03 – Blockchain và ứng dụng (CSC15010), HCMUS**
Sinh viên: **Lê Đình Minh Quân – 23127460**

Repo này chứa lời giải của 6 challenge đầu tiên trên [speedrunethereum.com](https://speedrunethereum.com), mỗi challenge là một dự án [Scaffold-ETH 2](https://scaffoldeth.io) (Hardhat 3 + Next.js) riêng, tạo bằng `npx create-eth@2.1.0 -s hardhat -e challenge-<tên>`.

| # | Challenge | Thư mục | Hợp đồng nộp | Giao diện (Vercel) | Hợp đồng đã verify (Sepolia) |
|---|---|---|---|---|---|
| 0 | Tokenization (NFT) | [`challenge-0-tokenization`](challenge-0-tokenization) | `YourCollectible` | [sre-0-tokenization-23127460.vercel.app](https://sre-0-tokenization-23127460.vercel.app) | [`0xfdab…a0a9`](https://sepolia.etherscan.io/address/0xfdab7c17218aba5d110294202eab3a38fe41a0a9#code) |
| 1 | Crowdfunding | [`challenge-1-crowdfunding`](challenge-1-crowdfunding) | `CrowdFund` | [sre-1-crowdfunding-23127460.vercel.app](https://sre-1-crowdfunding-23127460.vercel.app) | [`0xd4f0…c54d`](https://sepolia.etherscan.io/address/0xd4f0684a5c6171416c5d9b5d58285419f0e4c54d#code) |
| 2 | Token Vendor | [`challenge-2-token-vendor`](challenge-2-token-vendor) | `Vendor` | [sre-2-token-vendor-23127460.vercel.app](https://sre-2-token-vendor-23127460.vercel.app) | [`0x8ad7…83b0`](https://sepolia.etherscan.io/address/0x8ad7698dc6ddc308ac1e60585cf482281c6a83b0#code) |
| 3 | Dice Game | [`challenge-3-dice-game`](challenge-3-dice-game) | `RiggedRoll` | [sre-3-dice-game-23127460.vercel.app](https://sre-3-dice-game-23127460.vercel.app) | [`0xafbc…7d52`](https://sepolia.etherscan.io/address/0xafbc095ae2cd521989f3c92910879a7e3e9c7d52#code) |
| 4 | Build a DEX | [`challenge-4-dex`](challenge-4-dex) | `DEX` | [sre-4-dex-23127460.vercel.app](https://sre-4-dex-23127460.vercel.app) | [`0xe9eb…7105`](https://sepolia.etherscan.io/address/0xe9eb82c235c15b28901c9ce0ca7750edb2037105#code) |
| 5 | Oracles | [`challenge-5-oracles`](challenge-5-oracles) | `OptimisticOracle` | [sre-5-oracles-23127460.vercel.app](https://sre-5-oracles-23127460.vercel.app) | [`0xe9ae…1613`](https://sepolia.etherscan.io/address/0xe9aeccd18c8e09f8499d9c15ce3ca3822bf51613#code) |

- Hồ sơ trên Speedrun Ethereum: <https://speedrunethereum.com/builders/0x5B184A8aAF2f3e661B67259653c25071C1e91c9f>
- Mạng: Sepolia (chain id 11155111). Ví deploy: `0x0CA4FA8a2E845f949158baE5be5D6a4fdF089A17`; ví MetaMask dùng trên giao diện (owner của #2, #3; nhận 10 BAL ở #4): `0x5B184A8aAF2f3e661B67259653c25071C1e91c9f`. Địa chỉ mọi hợp đồng nằm trong `packages/hardhat/deployments/sepolia/` của từng thư mục.

Mỗi thư mục có file `NOTES_VI.md` giải thích hợp đồng, ý tưởng bảo mật chính và cách chạy test.

## Chạy thử một challenge trên máy

Cần Node ≥ 22.13, Yarn, Git. Trong thư mục challenge:

```bash
yarn install
yarn chain      # terminal 1: chuỗi Hardhat cục bộ
yarn deploy     # terminal 2: deploy hợp đồng lên chuỗi cục bộ
yarn start      # terminal 3: giao diện tại http://localhost:3000
yarn test       # chạy bộ test chính thức của challenge (cũng là bộ autograder dùng)
```

Giao diện trong repo đang trỏ tới Sepolia. Muốn giao diện đọc chuỗi cục bộ (có ví burner và nút Faucet), đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` thành `[chains.hardhat]` trước khi chạy `yarn start`.

## Kết quả kiểm thử (bộ test chính thức)

| # | Challenge | Số test đạt |
|---|---|---|
| 0 | Tokenization | 3/3 |
| 1 | Crowdfunding | 13/13 |
| 2 | Token Vendor | 13/13 |
| 3 | Dice Game | 8/8 |
| 4 | Build a DEX | 12/12 |
| 5 | Oracles | 81/81 |

## Ghi chú thiết kế

- **#1 Crowdfunding**: `deadline = block.timestamp + 2 hours` (README khuyên dùng thời gian dài hơn 30 giây khi chạy trên testnet); có thêm modifier `notCompleted` (side quest) để tiền không bị kẹt sau khi đã gửi cho `FundingRecipient`.
- **#2 Token Vendor**, **#3 Dice Game**: script deploy chuyển quyền owner cho địa chỉ trong biến `OWNER_ADDRESS` (ví MetaMask dùng trên giao diện); không đặt thì giữ deployer làm owner. **#4 DEX** không có owner, `OWNER_ADDRESS` chỉ là ví nhận 10 BAL.
- **#3 Dice Game**: số ETH nạp sẵn cho `DiceGame` lấy từ biến `DICE_GAME_FUNDING` (mặc định 0,05 ETH như README; bản Sepolia dùng 0,005 ETH) và chỉ nạp khi game chưa có tiền, nên chạy lại `yarn deploy` không gửi ETH hai lần.
- **#4 DEX**: `withdraw()` trả token trước rồi mới trả ETH để chặn reentrancy qua lời gọi gửi ETH; lượng thanh khoản khởi tạo lấy từ biến `DEX_INIT_AMOUNT` (mặc định 5 như README; bản Sepolia dùng 0,01 ETH + 0,01 BAL).
- **#5 Oracles**: theo README; vài kiểm tra chặt hơn bản tham khảo (giá đã cũ → `NoOraclesAvailable`, `claimRefund` với id không tồn tại → `AssertionNotFound`).
