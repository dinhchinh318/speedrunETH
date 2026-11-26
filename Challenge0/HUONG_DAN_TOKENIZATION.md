# Hướng dẫn đầy đủ — SpeedRun Ethereum Challenge 0: Tokenization

> Tài liệu giải thích challenge, cấu trúc project, cách contract và giao diện hoạt động, quy trình đã làm cho project này, lỗi đã gặp và cách nộp lại bài. Các lệnh được chạy từ thư mục `Challenge0/challenge-tokenization`.

## 1. Challenge yêu cầu làm gì?

Challenge Tokenization yêu cầu tạo một ứng dụng NFT có thể:

1. Tạo (mint) NFT cho ví đang kết nối.
2. Hiển thị NFT mà ví đó sở hữu.
3. Chuyển (transfer) NFT cho địa chỉ ví khác.
4. Chạy contract trên Ethereum testnet, ở đây là **Sepolia**.
5. Đưa giao diện lên web công khai và nộp liên kết trên SpeedRun Ethereum.

NFT trong challenge theo chuẩn **ERC-721**. Mỗi token có `tokenId` riêng; blockchain lưu ai sở hữu token. Ảnh, tên, mô tả thường nằm trong metadata bên ngoài blockchain. NFT lưu URI để tra metadata đó.

Luồng chính:

```text
Ví người dùng → giao diện Next.js → contract YourCollectible trên Sepolia
                         │                    │
                         └→ upload metadata lên IPFS
                                              └→ mint / transfer và phát event Transfer
```

## 2. Cấu trúc project

- `packages/hardhat/`: Solidity contract, script deploy, cấu hình mạng và test.
- `packages/nextjs/`: giao diện web, kết nối ví và các hook gọi contract.
- `packages/hardhat/contracts/YourCollectible.sol`: contract NFT.
- `packages/hardhat/deploy/01_deploy_your_collectible.ts`: script deploy.
- `packages/nextjs/contracts/deployedContracts.ts`: ABI và địa chỉ contract cho frontend; file này được sinh/cập nhật khi deploy, không sửa tay.
- `packages/nextjs/app/myNFTs/`: trang mint và xem NFT.
- `packages/nextjs/app/transfers/`: trang đọc các event chuyển NFT.
- `packages/nextjs/utils/tokenization/`: metadata mẫu và hàm làm việc với IPFS.

## 3. Contract NFT hoạt động ra sao?

`YourCollectible` kết hợp các extension ERC-721 của OpenZeppelin:

- `ERC721`: quy tắc sở hữu, phê duyệt và chuyển NFT.
- `ERC721Enumerable`: liệt kê NFT của một ví qua `tokenOfOwnerByIndex`.
- `ERC721URIStorage`: lưu URI metadata riêng cho từng token.
- `Ownable`: theo dõi owner của contract. Hàm mint trong challenge vẫn công khai.

Các phần chính:

- `constructor()`: đặt tên collection `YourCollectible`, ký hiệu `YCB`, và đặt người deploy làm owner.
- `tokenIdCounter`: bộ đếm token; mỗi lần mint tăng thêm một.
- `mintItem(address to, string memory uri)`: tạo token mới cho `to`, rồi lưu URI metadata.
- `_baseURI()`: đặt tiền tố metadata là `https://ipfs.io/ipfs/`.
- `_update`, `_increaseBalance`, `tokenURI`, `supportsInterface`: override để Solidity kết hợp đúng các hàm trùng tên từ nhiều contract cha.

`mintItem` đang là `public`, vì vậy ai cũng có thể gọi để mint. Đây là thiết kế challenge; một ứng dụng thương mại có thể cần giới hạn quyền mint.

## 4. Cài dependencies và chạy local

Project yêu cầu Node.js từ `22.10.0`; Yarn phiên bản khai báo là `4.13.0`. Mở terminal ở thư mục project:

```powershell
cd C:/CQ23/BlockChain/SpeedrunETH/Challenge0/challenge-tokenization
yarn install
```

Chạy local theo thứ tự, mỗi lệnh trong một terminal riêng:

**Terminal 1 — blockchain giả lập:**

```powershell
yarn chain
```

Hardhat chạy blockchain trên máy, thường ở `http://127.0.0.1:8545`. Tài khoản ở đây có ETH giả để phát triển; đây không phải Sepolia.

**Terminal 2 — compile và deploy lên blockchain local:**

```powershell
yarn deploy
```

**Terminal 3 — Next.js:**

```powershell
yarn start
```

Mở `http://localhost:3000`. Các lệnh kiểm tra có sẵn là `yarn compile`, `yarn test`, `yarn lint`. Test và deploy local không làm thay đổi contract trên Sepolia.

## 5. Mint, xem và chuyển NFT ở frontend

### Mint

Trang `/myNFTs` yêu cầu kết nối ví. Khi bấm Mint NFT, frontend:

1. Đọc `tokenIdCounter` và chọn metadata mẫu kế tiếp.
2. Upload metadata lên IPFS qua API route `/api/ipfs/add`.
3. Nhận CID/path của metadata.
4. Gọi `mintItem(địa_chỉ_ví, path)` trên `YourCollectible`.
5. Đợi ví ký và blockchain xác nhận giao dịch.

Blockchain giữ quyền sở hữu và URI; IPFS giữ metadata. Do đó ảnh và thông tin hiển thị được tải riêng từ metadata.

### Xem NFT của ví

`MyHoldings.tsx` đọc `balanceOf(ví)`, liệt kê token bằng `tokenOfOwnerByIndex`, đọc `tokenURI`, rồi tải metadata từ IPFS để hiện thẻ NFT.

### Chuyển NFT

`NFTCard.tsx` nhận địa chỉ người nhận và gọi `transferFrom(chủ_hiện_tại, người_nhận, tokenId)`. Giao dịch cần được ký bởi owner hoặc người đã được owner cấp quyền.

Trang `/transfers` đọc event `Transfer` của contract và hiển thị token ID, địa chỉ gửi, địa chỉ nhận.

## 6. Chuẩn bị Sepolia và tài khoản deploy

Nếu chưa có tài khoản deploy, chạy từ thư mục project:

```powershell
yarn generate
```

Lệnh tạo ví và lưu private key ở dạng mã hóa trong `packages/hardhat/.env`; bạn đặt mật khẩu và cần nhớ mật khẩu đó để deploy. Nếu đã có tài khoản thì không cần tạo ví mới. Dùng `yarn account` để xem địa chỉ và số dư.

Có thể tạo `packages/hardhat/.env` từ `.env.example` nếu chưa có. Biến tùy chọn có `ALCHEMY_API_KEY` và `ETHERSCAN_API_KEY`. Cấu hình có RPC/API mặc định để thử nghiệm. Không commit hoặc gửi private key, `.env`, mật khẩu hay API key riêng.

Tài khoản deploy phải có **Sepolia ETH** để trả gas. Kiểm tra số dư bằng:

```powershell
yarn account
```

Cấu hình `packages/hardhat/hardhat.config.ts` khai báo mạng Sepolia. Cấu hình `packages/nextjs/scaffold.config.ts` đặt `targetNetworks: [chains.sepolia]` để frontend kết nối đúng mạng. RPC tùy chỉnh có thể đặt qua `SEPOLIA_RPC_URL`.

## 7. Deploy contract lên Sepolia

Chạy:

```powershell
yarn deploy --network sepolia
```

Nhập mật khẩu đã đặt cho ví deploy. Script compile contract, gửi giao dịch tạo contract lên Sepolia, rồi cập nhật ABI/địa chỉ cho frontend trong `packages/nextjs/contracts/deployedContracts.ts`.

### Lỗi gas đã gặp

Lần deploy đầu báo `out of gas: gas required exceeds: 5000000`. Gas limit của giao dịch tạo contract thấp hơn mức cần. Đây không có nghĩa Sepolia hết ETH. Trong project này, `packages/hardhat/deploy/01_deploy_your_collectible.ts` đặt gas limit `12_000_000` riêng cho Sepolia; sau đó deploy thành công. Ví vẫn cần đủ test ETH để trả phí gas thực tế.

### Kết quả deploy của project

- **Contract address:** `0xd6e23e9c84d0253001458157586d96d9deddbac4`
- **Transaction hash của giao dịch deploy:** `0xba58e2821e7290996ae82baa762d2441b6d89692ef04440681f9e96d61c50f5c`
- [Trang contract trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0xd6e23e9c84d0253001458157586d96d9deddbac4)
- [Trang transaction deploy trên Sepolia Etherscan](https://sepolia.etherscan.io/tx/0xba58e2821e7290996ae82baa762d2441b6d89692ef04440681f9e96d61c50f5c)

Đây là hai loại mã khác nhau: transaction hash xác định giao dịch; contract address xác định contract được tạo. Trên Etherscan, `/tx/<hash>` là trang giao dịch, còn `/address/<address>` là trang địa chỉ/contract.

## 8. Verify contract trên Etherscan

Chạy sau khi deploy thành công:

```powershell
yarn verify --network sepolia
```

Verify công bố source/configuration khớp với bytecode tại địa chỉ contract để người khác đọc code trên Etherscan. Nếu hiện `already verified`, contract đã được xác minh; đó là kết quả ổn. Thông báo dùng shared Etherscan API key chỉ nói key dùng chung có thể bị rate limit.

Nếu báo Sepolia chưa có deployments, deploy chưa được ghi nhận thành công trong môi trường đó; verify không tự tạo contract. Hãy deploy thành công rồi verify lại.

## 9. Deploy frontend lên Vercel

Frontend nằm trong `packages/nextjs`. Từ thư mục project chạy:

```powershell
yarn vercel
```

Đăng nhập Vercel nếu được hỏi, chọn scope, tạo hoặc liên kết project và để Vercel build Next.js. CLI tạo cấu hình liên kết `.vercel`. Để redeploy production về sau:

```powershell
yarn vercel --prod
```

Lần đầu Vercel build báo `module-not-found` bên trong Coinbase CDP SDK/x402. Đây là lỗi resolve dependency khi build frontend, khác với deploy Solidity. Log đã gửi thiếu dòng đầy đủ nêu module cụ thể không resolve được, nên không đủ dữ liệu để nói chính xác module nào. Build/deploy sau đó đã hoàn tất; project hiện có Yarn resolution cho `@coinbase/cdp-sdk`, vì vậy cần giữ `yarn.lock` đồng bộ với package.json.

Link production đã nhận được:

[Mở ứng dụng Tokenization](https://challenge0-nine.vercel.app)

Trên ứng dụng, kết nối MetaMask/ví tương thích và chuyển sang Sepolia để thử mint. Nếu frontend không tìm thấy contract, kiểm tra `targetNetworks` và địa chỉ trong `deployedContracts.ts`, rồi build/deploy lại frontend.

## 10. Sửa bài rejected và resubmit

Reviewer báo link `/tx/0xba58...` không phải địa chỉ hợp lệ. Nguyên nhân là đã gửi **transaction hash** tại nơi reviewer cần **contract address**.

Thay link contract bằng URL có `/address/`:

```text
https://sepolia.etherscan.io/address/0xd6e23e9c84d0253001458157586d96d9deddbac4
```

Giữ link Demo là ứng dụng Vercel:

```text
https://challenge0-nine.vercel.app
```

Mở trang Tokenization trên SpeedRun Ethereum, chỉnh submission hiện tại, cập nhật đúng link contract rồi bấm **resubmit**. Có thể mở link `/address/...` trước để xác nhận Etherscan hiển thị `YourCollectible`. Không dùng link `/tx/...` trong ô được kiểm tra như contract address.

## 11. Lỗi đã gặp, giải thích ngắn

| Lỗi/thông báo | Ý nghĩa | Cách xử lý |
|---|---|---|
| Vercel `module-not-found` trong Coinbase CDP SDK/x402 | Build frontend không resolve được module của dependency. | Đọc thông báo đầy đủ có tên module, đồng bộ dependency và lockfile, build lại. Không phải lỗi Solidity. |
| `the environment sepolia has zero deployments` | Chưa có deployment thành công được ghi cho mạng Sepolia trong lần chạy đó. | Deploy contract thành công rồi mới verify. |
| `out of gas ... exceeds: 5000000` | Gas limit giao dịch tạo contract quá thấp. | Script Sepolia hiện đặt gas limit `12_000_000`; ví vẫn phải có đủ Sepolia ETH. |
| `/tx/<hash> is not a valid address` | Đã đưa transaction hash vào nơi cần contract address. | Dùng URL `/address/0xd6e23e9c84d0253001458157586d96d9deddbac4`, rồi resubmit. |
| `already verified` | Contract đã được verify trên explorer. | Đây là kết quả bình thường; dùng link contract `/address/...` khi nộp. |

## 12. Checklist nộp bài

- [x] `YourCollectible` đã deploy lên Sepolia.
- [x] ABI và contract address được cập nhật cho frontend.
- [x] Contract đã verify hoặc Etherscan báo đã verify.
- [x] Frontend đã deploy lên Vercel.
- [ ] Submission dùng Etherscan `/address/...` thay vì `/tx/...`.
- [ ] Bấm resubmit; sau đó xem trạng thái và comment/review mới trên SpeedRun Ethereum.

## 13. Từ vựng cần nhớ

- **Contract address:** địa chỉ contract sau khi deploy; dùng để đọc/gọi contract và nhận diện contract trên explorer.
- **Transaction hash:** mã nhận diện giao dịch; có trang `/tx/` riêng.
- **Gas:** đơn vị đo lượng tính toán cần cho giao dịch; phí trả bằng ETH trên mạng tương ứng.
- **Testnet:** mạng thử nghiệm như Sepolia, dùng test ETH.
- **ABI:** mô tả hàm/event của contract để frontend biết cách gọi và đọc dữ liệu.
- **IPFS CID/path:** mã tham chiếu đến metadata upload lên IPFS.
- **Verify:** xác minh source/configuration khớp với bytecode tại contract address trên explorer.
