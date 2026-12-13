# Speedrun Ethereum

Bộ bài thực hành Solidity và Scaffold-ETH 2. Mỗi challenge là một project riêng, gồm smart contract, test Hardhat, frontend Next.js và hướng dẫn tiếng Việt.

## Các challenge

| Challenge | Nội dung | Hướng dẫn | Mã nguồn |
| --- | --- | --- | --- |
| 1 · Crowdfunding | Góp ETH, chốt chiến dịch khi đạt mục tiêu và hoàn tiền khi thiếu vốn. | [Hướng dẫn](Challenge1/HUONG_DAN_CROWDFUNDING.md) | [Project](Challenge1/challenge-crowdfunding) |
| 2 · Token Vendor | Mua bán token ERC-20 và cấp quyền chi tiêu bằng allowance. | [Hướng dẫn](Challenge2/HUONG_DAN_TOKEN_VENDOR.md) | [Project](Challenge2/challenge-token-vendor) |
| 3 · Dice Game | Tìm hiểu cách trò chơi lấy dữ liệu block để tạo kết quả trên Ethereum. | [Hướng dẫn](Challenge3/HUONG_DAN_DICE_GAME.md) | [Project](Challenge3/challenge-dice-game) |
| 4 · DEX | Xây pool ETH/BAL, định giá theo công thức constant product và quản lý thanh khoản. | [Hướng dẫn](Challenge4/HUONG_DAN_DEX.md) | [Project](Challenge4/challenge-dex) |
| 5 · Oracles | So sánh Whitelist, Staking và Optimistic Oracle. | [Hướng dẫn](Challenge5/HUONG_DAN_ORACLES.md) | [Project](Challenge5/challenge-oracles) |
| 6 · Over-Collateralized Lending | Thế chấp ETH để vay CORN, trả nợ, thanh lý, thử Flash Loan và Leverage. | [Hướng dẫn](Challenge6/HUONG_DAN_LENDING.md) | [Project](Challenge6/challenge-over-collateralized-lending) |

Nếu mới làm quen với Scaffold-ETH 2, bắt đầu với [Challenge 0 · Tokenization](Challenge0/HUONG_DAN_TOKENIZATION.md) để thực hành mint và chuyển NFT. [Mã nguồn Challenge 0](Challenge0/challenge-tokenization)

## Chạy một challenge trên máy

Dùng Node.js từ `22.13.0` và Yarn 4. Mỗi project ghi phiên bản Yarn trong `package.json`. Các lệnh dưới đây dùng Challenge 6 làm ví dụ.

```bash
cd Challenge6/challenge-over-collateralized-lending
yarn install --immutable
yarn test
```

Để mở frontend, chạy ba lệnh sau ở ba terminal riêng trong cùng thư mục project.

| Terminal | Lệnh | Mục đích |
| --- | --- | --- |
| 1 | `yarn chain` | Khởi động blockchain Hardhat local. |
| 2 | `yarn deploy` | Deploy contract và cập nhật ABI cho frontend. |
| 3 | `yarn start` | Mở giao diện tại [localhost:3000](http://localhost:3000). |

Khi chạy local, dùng `chains.hardhat` trong `packages/nextjs/scaffold.config.ts`. Mỗi project có thể dùng chung cổng 8545 và 3000, nên hãy dừng project cũ trước khi chuyển sang project khác.

## Deploy và nộp bài

1. Trong thư mục project, tạo ví deploy bằng `yarn generate` nếu cần, rồi nạp Sepolia ETH cho ví.
2. Chạy `yarn deploy --network sepolia` và hoàn tất các bước khởi tạo riêng ở hướng dẫn của challenge.
3. Chạy `yarn verify --network sepolia` để xác minh source contract trên Etherscan.
4. Đổi `targetNetworks` thành `[chains.sepolia]`, kiểm tra frontend rồi chạy `yarn vercel --prod`.
5. Nộp URL frontend và URL Etherscan của contract chính theo [hướng dẫn Speedrun Ethereum](https://speedrunethereum.com/guides/how-a-full-stack-ethereum-app-is-structured).

Với Challenge 6, frontend ở [challenge6-theta.vercel.app](https://challenge6-theta.vercel.app) và contract chính là [Lending trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0x6c89e1603cef071a2dba02bf2bf67b8eb61e3dba).
