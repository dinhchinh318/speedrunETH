# Hướng dẫn đầy đủ — Speedrun Ethereum Challenge 6 · Over-Collateralized Lending

Challenge xây một ứng dụng cho vay trên Sepolia. Người dùng gửi ETH làm tài sản thế chấp, vay token CORN và trả nợ để rút lại ETH. Nếu giá thay đổi làm tỷ lệ thế chấp xuống dưới **120%**, một liquidator có thể trả nợ thay và nhận một phần ETH thế chấp.

Các lệnh trong bài chạy từ [thư mục project](challenge-over-collateralized-lending). [Đề bài chính thức](https://speedrunethereum.com/challenge/over-collateralized-lending)

## 1. Các contract

| Contract | Vai trò |
| --- | --- |
| [`Lending`](challenge-over-collateralized-lending/packages/hardhat/contracts/Lending.sol) | Ghi số dư ETH thế chấp và nợ CORN của mỗi ví. Xử lý nạp, rút, vay, trả nợ, thanh lý và Flash Loan. |
| [`Corn`](challenge-over-collateralized-lending/packages/hardhat/contracts/Corn.sol) | Token ERC-20 có 18 chữ số thập phân. Owner có quyền mint qua `mintTo()`. |
| [`CornDEX`](challenge-over-collateralized-lending/packages/hardhat/contracts/CornDEX.sol) | Đổi ETH/CORN và cung cấp giá cho Lending qua `currentPrice()`. Giá là số CORN nhận được khi đổi 1 ETH theo dự trữ hiện tại. |
| [`MovePrice`](challenge-over-collateralized-lending/packages/hardhat/contracts/MovePrice.sol) | Contract hỗ trợ thay đổi giá trong môi trường thử nghiệm. |
| [`FlashLoanLiquidator`](challenge-over-collateralized-lending/packages/hardhat/contracts/FlashLoanLiquidator.sol) | Dùng Flash Loan để thanh lý rồi đổi một phần ETH nhận được sang CORN để hoàn trả. |
| [`Leverage`](challenge-over-collateralized-lending/packages/hardhat/contracts/Leverage.sol) | Tự lặp nạp, vay và swap khi mở vị thế. Khi đóng, dùng CORN hoặc swap ETH để trả nợ. |

Frontend chính ở [`/dashboard`](challenge-over-collateralized-lending/packages/nextjs/app/dashboard/page.tsx). Debug Tab cho phép gọi trực tiếp các hàm từ ABI. [Script deploy](challenge-over-collateralized-lending/packages/hardhat/deploy/00_deploy_contracts.ts) cập nhật địa chỉ và ABI mà frontend dùng.

## 2. Nạp, vay, trả nợ và rút

Lending lưu ETH theo wei và CORN theo đơn vị nhỏ nhất của token. Hai số này cùng dùng thang `10^18`. Contract đổi ETH thế chấp sang giá trị CORN trước khi so với khoản nợ.

```text
Giá trị thế chấp (CORN) = số ETH thế chấp × giá ETH tính theo CORN
Tỷ lệ thế chấp (%) = giá trị thế chấp (CORN) ÷ nợ (CORN) × 100
```

Ví dụ, với 1 ETH trị giá 1.200 CORN, khoản nợ 1.000 CORN cho tỷ lệ đúng 120%, trước khi tính đến thay đổi giá.

1. `addCollateral()` nhận ETH và cộng vào `s_userCollateral[msg.sender]`.
2. `borrowCorn(amount)` cập nhật `s_userBorrowed` rồi kiểm tra tỷ lệ trước khi chuyển CORN từ pool. Vị thế phải đạt ít nhất 120%.
3. Trước khi trả nợ, ví dùng `Corn.approve(Lending, amount)` để cấp allowance. Sau đó `repayCorn(amount)` kéo CORN vào pool và giảm dư nợ.
4. `withdrawCollateral(amount)` trừ số dư thế chấp rồi kiểm tra tỷ lệ sau khi rút. Nếu tỷ lệ xuống dưới 120%, giao dịch revert với `Lending__UnsafePositionRatio`. Ví đã trả hết nợ có thể rút hết ETH thế chấp.

`getMaxBorrowAmount()` trả mức **tổng nợ** mà lượng ETH đã cho có thể bảo đảm ở giá hiện tại. `getMaxWithdrawableCollateral()` làm tròn lên lượng ETH tối thiểu cần giữ và trả phần có thể rút. Khi phần được rút bằng 0, giá trị trả về là 0.

## 3. Thanh lý

Khi `isLiquidatable(user)` trả về `true`, liquidator có thể approve CORN cho Lending rồi gọi `liquidate(user)`. Lending thu đủ CORN để xóa nợ, tính phần ETH quy đổi và cộng thưởng 10%. Tổng ETH trả cho liquidator được giới hạn bởi số ETH còn thế chấp của người vay.

## 4. Hai side quest

**Flash Loan.** `Lending.flashLoan()` gửi CORN cho contract nhận, gọi callback `executeOperation()`, rồi kéo lại đúng lượng CORN đã cho vay trong cùng giao dịch. Nếu callback hoặc bước hoàn trả thất bại, cả giao dịch revert. `FlashLoanLiquidator` chỉ nhận callback từ Lending và chỉ gửi cho người khởi tạo phần ETH dư của giao dịch hiện tại.

**Leverage.** Ví deploy là owner của contract, có thể dùng `transferOwnership()` nếu cần đổi ví quản lý. `openLeveragedPosition(reserve)` nạp ETH, vay thêm CORN trong hạn mức rồi swap CORN lấy ETH để tiếp tục nạp. `reserve` là ngưỡng dừng vay sau khi nạp số ETH còn lại. `closeLeveragedPosition()` dùng CORN đang có hoặc đổi ETH để trả nợ từng phần. Khi nợ về 0, contract rút số ETH thế chấp còn lại. Mỗi lần mở hoặc đóng thực hiện tối đa 32 vòng. Nếu không còn tài sản khả dụng để trả nợ, vị thế vẫn mở.

## 5. Chạy local và test

Cài dependency trong thư mục project.

```bash
cd Challenge6/challenge-over-collateralized-lending
yarn install --immutable
```

Giữ `targetNetworks: [chains.hardhat]` trong [`scaffold.config.ts`](challenge-over-collateralized-lending/packages/nextjs/scaffold.config.ts), rồi chạy ba terminal.

| Terminal | Lệnh |
| --- | --- |
| Blockchain local | `yarn chain` |
| Deploy và cấp thanh khoản local | `yarn deploy` |
| Frontend | `yarn start` |

Mở [dashboard local](http://localhost:3000/dashboard). Để thử luồng cơ bản, nạp ETH, vay một lượng CORN còn cách ngưỡng 120%, approve và trả nợ, rồi rút ETH. `yarn simulate` chạy bot mô phỏng giao dịch trên mạng local.

```bash
yarn test
yarn test --grep "Collateral Operations"
yarn test --grep "Lending side quests"
yarn next:build
```

[`Lending.ts`](challenge-over-collateralized-lending/packages/hardhat/test/Lending.ts) kiểm tra các chức năng chính. [`SideQuests.ts`](challenge-over-collateralized-lending/packages/hardhat/test/SideQuests.ts) kiểm tra giới hạn rút, callback Flash Loan, thanh lý và luồng mở/đóng Leverage.

## 6. Deploy, verify và nộp bài

Chuẩn bị ví deploy và Sepolia ETH để trả gas. Nếu đã có ví deploy, tiếp tục dùng ví đó.

```bash
yarn generate
yarn account
yarn deploy --network sepolia
yarn verify --network sepolia
```

Script chỉ tự cấp CORN cho Lending và khởi tạo CornDEX ở mạng local. Sau khi deploy mới lên Sepolia, kiểm tra `CornDEX.totalLiquidity()` và `Corn.balanceOf(Lending)` trong Debug Tab. Nếu pool chưa khởi tạo, owner mint CORN cho ví deploy, approve CornDEX rồi gọi `CornDEX.init(tokens)` kèm Sepolia ETH. Owner cũng cần mint CORN vào Lending để pool có token cho vay.

Đổi cấu hình frontend thành `targetNetworks: [chains.sepolia]`, chọn Sepolia trong ví và kiểm tra app trước khi publish.

```bash
yarn next:build
yarn vercel --prod
```

| Ô nộp bài | URL |
| --- | --- |
| Contract URL | [`Lending` đã verify trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0x6c89e1603cef071a2dba02bf2bf67b8eb61e3dba) |
| Frontend URL | [challenge6-theta.vercel.app](https://challenge6-theta.vercel.app) |

Các địa chỉ triển khai khác nằm trong [`deployments/sepolia`](challenge-over-collateralized-lending/packages/hardhat/deployments/sepolia). Địa chỉ `0x5fb7…0cd3` thuộc contract hỗ trợ `MovePrice`.

## 7. Lỗi đã gặp

| Dấu hiệu | Nguyên nhân và cách xử lý |
| --- | --- |
| `create-eth` báo `"mkdir" is not recognized` trên Windows | Tạo thư mục đích trống trong CMD trước, rồi chạy lại lệnh scaffold. |
| Test rút ETH báo thiếu `Lending__UnsafePositionRatio` | Nhóm `Collateral Operations` có cả case vay rồi rút ETH. Case này cần `borrowCorn()` và kiểm tra tỷ lệ sau khi rút. |
| `HHE910` tại `Leverage.sol` | `Leverage` cần hai hàm view `getMaxBorrowAmount()` và `getMaxWithdrawableCollateral()` trong `Lending`. |
| Vercel báo `Can't resolve 'recharts'` | Khai báo `recharts` trong dependency của workspace `@se-2/nextjs`, rồi chạy `yarn next:build`. |
| Yarn báo `EPERM` ở file `tailwindcss-oxide…node` | Dừng Next.js dev server đang giữ file, chạy `yarn install --immutable`, rồi bật lại `yarn start`. |

Mô hình giá dùng trực tiếp báo giá của một DEX để minh họa thế chấp và thanh lý trên testnet.
