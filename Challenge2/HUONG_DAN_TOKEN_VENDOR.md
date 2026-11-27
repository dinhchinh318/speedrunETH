# Hướng dẫn đầy đủ — SpeedRun Ethereum Challenge 2: Token Vendor

Tài liệu này giải thích challenge Token Vendor và project hiện tại: hai contract ERC-20/Vendor, cách chúng tương tác, frontend, quy trình deploy Sepolia, verify Etherscan, các lỗi đã gặp và cách nộp bài.

> Các lệnh chạy từ thư mục `Challenge2/challenge-token-vendor`. Không ghi private key, mật khẩu ví hay nội dung `.env` vào tài liệu hoặc GitHub.

## 1. Challenge yêu cầu làm gì?

Challenge tạo một token ERC-20 tên **Gold**, ký hiệu **GLD**, và một `Vendor` đổi ETH lấy GLD hoặc mua lại GLD với tỷ giá cố định:

- **1 ETH đổi 100 GLD.**
- `YourToken` tạo tổng cộng 1000 GLD lúc deploy.
- `Vendor` giữ một phần token làm hàng tồn kho để bán.
- ETH khách trả khi mua được giữ lại trong Vendor và có thể làm thanh khoản mua lại token.
- Người bán token phải cấp quyền cho Vendor trước bằng `approve`, sau đó gọi `sellTokens`.

```text
Mua:   Người dùng ── ETH ──> Vendor ── GLD ──> Người dùng
                              ▲
                              └── YourToken.transfer(...)

Bán:   Người dùng ── approve(Vendor, số GLD) ──> YourToken
        Người dùng ── sellTokens(số GLD) ───────> Vendor
        Vendor ── transferFrom(GLD) ────────────> Vendor
        Vendor ── ETH ──────────────────────────> Người dùng
```

Đây là quầy đổi token dùng tỷ giá cố định trong code. Nó chưa phải một AMM có đường cong giá như Uniswap và không tham chiếu giá thị trường.

## 2. Cấu trúc project

- `packages/hardhat/contracts/YourToken.sol`: token ERC-20 GLD.
- `packages/hardhat/contracts/Vendor.sol`: bán, mua lại GLD và cho owner rút ETH.
- `packages/hardhat/deploy/00_deploy_your_token.ts`: deploy token trước.
- `packages/hardhat/deploy/01_deploy_vendor.ts`: deploy Vendor, chuyển token vào Vendor và chuyển quyền owner.
- `packages/hardhat/test/Vendor.ts`: test theo các checkpoint.
- `packages/nextjs/app/token-vendor/page.tsx`: trang mua/chuyển token; phần bán đang được comment trong source hiện tại.
- `packages/nextjs/app/events/page.tsx`: trang đọc event mua token; phần event bán cũng đang được comment.
- `packages/nextjs/utils/scaffold-eth/priceInWei.ts`: chuyển đổi giữa số token hiển thị, token base units và wei ETH.
- `packages/nextjs/contracts/deployedContracts.ts`: ABI và địa chỉ cho frontend; file được sinh/cập nhật lúc deploy, không sửa tay.
- `packages/nextjs/scaffold.config.ts`: cấu hình chain mà giao diện kết nối.

## 3. ERC-20 và đơn vị token

ERC-20 là chuẩn token có các hàm quen thuộc như `balanceOf`, `transfer`, `approve` và `transferFrom`. `YourToken` kế thừa contract ERC-20 của OpenZeppelin để có sẵn những quy tắc này.

OpenZeppelin ERC-20 mặc định dùng **18 decimals**. Blockchain lưu số nguyên base units, còn giao diện thường hiển thị số token đã chia cho `10^18`:

```text
1 GLD   = 1,000,000,000,000,000,000 base units
100 GLD = 100 * 10^18 base units
```

Trong Solidity, chữ `ether` chỉ là đơn vị nhân `10^18`; nó không biến GLD thành ETH.

## 4. `YourToken.sol` tạo nguồn cung thế nào?

Contract hiện tại:

```solidity
contract YourToken is ERC20 {
    constructor() ERC20("Gold", "GLD") {
        _mint(msg.sender, 1000 ether);
    }
}
```

1. `ERC20("Gold", "GLD")` đặt tên và ký hiệu.
2. `_mint` tạo đúng 1000 GLD và gán cho `msg.sender`, tức ví deploy.
3. Không có hàm mint công khai khác, nên sau deploy không thể gọi thêm token bằng giao diện này.

Nếu deployer và ví dùng frontend khác nhau, ví frontend ban đầu sẽ không thấy số dư cho đến khi nhận token qua `transfer`.

## 5. `Vendor.sol` hoạt động ra sao?

### State và constructor

```solidity
contract Vendor is Ownable {
    YourToken public immutable yourToken;
    uint256 public constant tokensPerEth = 100;

    constructor(address tokenAddress) Ownable(msg.sender) {
        yourToken = YourToken(tokenAddress);
    }
}
```

- `Vendor` kế thừa `Ownable` của OpenZeppelin. `Ownable(msg.sender)` đặt deployer ban đầu làm owner.
- `yourToken` lưu địa chỉ token liên quan; `immutable` nghĩa là chỉ gán một lần trong constructor.
- `tokensPerEth` là tỷ giá cố định 100 token cho mỗi ETH.

### `buyTokens()` — người dùng mua GLD

```solidity
if (msg.value == 0) revert InvalidEthAmount();
uint256 amountOfTokens = msg.value * tokensPerEth;
uint256 vendorBalance = yourToken.balanceOf(address(this));
if (vendorBalance < amountOfTokens) revert InsufficientVendorTokenBalance(vendorBalance, amountOfTokens);
yourToken.transfer(msg.sender, amountOfTokens);
emit BuyTokens(msg.sender, msg.value, amountOfTokens);
```

- Hàm `payable` nhận ETH trong cùng transaction.
- Vì ETH và token đều quy về base units với hệ số `10^18`, nhân `msg.value` với 100 tạo đúng số base units GLD tương ứng.
- Vendor kiểm tra lượng token tồn kho trước khi chuyển GLD cho khách.
- Ví dụ: gửi `0.1 ETH` sẽ nhận `10 GLD`.
- Event `BuyTokens` được phát để frontend hoặc explorer có thể đọc lịch sử giao dịch.

### `withdraw()` — owner rút ETH

```solidity
function withdraw() external onlyOwner {
    uint256 amount = address(this).balance;
    (bool success,) = owner().call{value: amount}("");
    if (!success) revert EthTransferFailed(owner(), amount);
}
```

`onlyOwner` chặn người khác rút. Hàm gửi toàn bộ ETH đang giữ trong Vendor tới owner bằng `call`. Nếu gửi thất bại, transaction revert với custom error.

### `sellTokens(uint256 amount)` — Vendor mua lại GLD

```solidity
if (amount == 0) revert InvalidTokenAmount();
uint256 amountOfETH = amount / tokensPerEth;
uint256 vendorEthBalance = address(this).balance;
if (vendorEthBalance < amountOfETH) revert InsufficientVendorEthBalance(vendorEthBalance, amountOfETH);
yourToken.transferFrom(msg.sender, address(this), amount);
(bool success,) = msg.sender.call{value: amountOfETH}("");
if (!success) revert EthTransferFailed(msg.sender, amountOfETH);
emit SellTokens(msg.sender, amount, amountOfETH);
```

Trình tự người bán cần làm:

1. Gọi `YourToken.approve(vendorAddress, amount)` để cấp allowance.
2. Gọi `Vendor.sellTokens(amount)`; Vendor dùng `transferFrom` kéo token đã được cấp phép.
3. Vendor kiểm tra đủ ETH dự trữ, gửi ETH cho người bán và phát event.

Đây là **hai transaction riêng**, nên ví cần ký cả hai. Ví dụ: bán `10 GLD` (`10 * 10^18` base units) sẽ nhận `0.1 ETH` nếu Vendor có đủ thanh khoản.

Phép chia số nguyên làm tròn xuống. Với số lượng token rất nhỏ, số ETH tính ra có thể bằng 0; giao diện hiện nhập số token theo đơn vị đầy đủ để tránh nhầm base units.

### Custom errors và events

| Tên | Khi nào xảy ra |
|---|---|
| `InvalidEthAmount()` | Gọi mua nhưng không gửi ETH. |
| `InsufficientVendorTokenBalance(available, required)` | Vendor thiếu GLD trong kho để bán. |
| `InvalidTokenAmount()` | Gọi bán với lượng token bằng 0. |
| `InsufficientVendorEthBalance(available, required)` | Vendor thiếu ETH để mua lại token. |
| `EthTransferFailed(to, amount)` | Gửi ETH qua `call` thất bại. |
| `BuyTokens(buyer, amountOfETH, amountOfTokens)` | Ghi lại lần mua. |
| `SellTokens(seller, amountOfTokens, amountOfETH)` | Ghi lại lần bán lại. |

## 6. Script deploy nối hai contract thế nào?

Deploy chạy theo thứ tự tên file:

1. `00_deploy_your_token.ts` deploy `YourToken`. Deployer nhận 1000 GLD.
2. `01_deploy_vendor.ts` lấy địa chỉ token và truyền vào constructor Vendor.
3. Với `SEND_TOKENS_TO_VENDOR = true`, script chuyển 1000 GLD vào Vendor để làm hàng bán.
4. Script gọi `transferOwnership(recipientAddress)`. Vì `FRONTEND_ADDRESS` hiện là chuỗi rỗng, `recipientAddress` mặc định là deployer.

Nếu muốn ví khác làm owner, điền địa chỉ ví đó vào `FRONTEND_ADDRESS`. Không nhập private key ở đây.

Khi `SEND_TOKENS_TO_VENDOR = false`, script không deploy Vendor ở nhánh này; thay vào đó có thể chuyển token sang ví frontend để thử phần ERC-20 cơ bản. Theo source hiện tại, biến này đang là `true`.

## 7. Frontend gọi contract như thế nào?

Trang `/token-vendor` dùng Scaffold-ETH hooks:

- `useScaffoldReadContract` đọc ký hiệu, số dư GLD và tỷ giá `tokensPerEth`.
- `useWatchBalance` đọc ETH trong Vendor.
- `useScaffoldWriteContract` gửi `buyTokens`, `transfer`, `approve` và `sellTokens`.
- `getTokenPrice` tính lượng ETH cần gửi khi mua một lượng GLD.
- `multiplyTo1e18` đổi số token người dùng nhập thành base units trước khi gọi contract.

Source hiện tại bật phần **Buy Tokens** và **Transfer Tokens**. Phần **Sell Tokens** trong `page.tsx` vẫn đang được comment; trong `events/page.tsx`, phần hiển thị `SellTokens` cũng đang comment. Contract có hàm mua lại, nhưng cần bật các đoạn giao diện đó nếu muốn người dùng thực hiện và xem bán token qua app.

Frontend hiện cấu hình `targetNetworks: [chains.hardhat]` trong `scaffold.config.ts`. Trước khi đưa app kết nối Sepolia lên Vercel, chuyển sang `chains.sepolia`, xác nhận `deployedContracts.ts` có địa chỉ Sepolia đúng và deploy lại giao diện.

## 8. Cài và chạy local

Yêu cầu Node.js `>=22.10.0`, Yarn `4.13.0`. Chạy từ thư mục project:

```powershell
cd C:/CQ23/BlockChain/SpeedrunETH/Challenge2/challenge-token-vendor
yarn install
```

Mở ba terminal riêng:

**Terminal 1 — blockchain local:**

```powershell
yarn chain
```

Đây là Hardhat blockchain trên máy; ETH trong đó là ETH giả lập.

**Terminal 2 — deploy local:**

```powershell
yarn deploy
```

**Terminal 3 — giao diện:**

```powershell
yarn start
```

Mở `http://localhost:3000`, kết nối burner wallet hoặc ví trên mạng local. Nếu cần deploy lại từ trạng thái mới và reset deployment local:

```powershell
yarn deploy --reset
```

## 9. Test theo checkpoint

Các bài test nằm trong `packages/hardhat/test/Vendor.ts`:

| Lệnh | Nội dung chính |
|---|---|
| `yarn test --grep "Checkpoint1"` | `YourToken` mint đúng 1000 GLD. |
| `yarn test --grep "Checkpoint2"` | Mua token, số dư và event `BuyTokens`. |
| `yarn test --grep "Checkpoint3"` | `withdraw` chỉ cho owner và gửi đúng ETH. |
| `yarn test --grep "Checkpoint4"` | `approve` + `sellTokens`, số dư, event và các điều kiện lỗi. |
| `yarn test` | Chạy tất cả checkpoint. |

Test chạy trên Hardhat local, không deploy lên Sepolia.

## 10. Deploy lên Sepolia

### Chuẩn bị tài khoản

- `yarn generate` tạo tài khoản deploy được mã hóa trong `.env`.
- `yarn account` xem địa chỉ và số dư.
- Ví deploy cần Sepolia ETH cho deploy `YourToken`, deploy `Vendor`, seed token và chuyển ownership.
- `.env` được loại trừ khỏi Git; chỉ commit template `.env.example`, không commit private key hoặc mật khẩu.

### Chạy deploy

```powershell
yarn deploy --network sepolia
```

Địa chỉ đang được ghi trong `packages/hardhat/deployments/sepolia`:

| Contract | Địa chỉ | Transaction deploy |
|---|---|---|
| `YourToken` | `0xdebed0e8bf87fec8bc916b6f25add72c623e3516` | `0xc329113a53a0ef22b6b313d3b610c3eb152bf882e2858d3a1ce6db0b0393ac2f` |
| `Vendor` | `0xc09bdccbe092a6fee5ea5f63e3af80d279383e82` | `0x471424a0505d6db2d1701c8ad02ba503706bd941ecc249f2ad9303a505deda77` |

Địa chỉ của Vendor trong frontend cũng được sinh vào `packages/nextjs/contracts/deployedContracts.ts`.

## 11. Verify trên Etherscan và link nộp

Chạy:

```powershell
yarn verify --network sepolia
```

Khi nộp Token Vendor challenge, README yêu cầu dùng **địa chỉ Vendor**, không phải địa chỉ YourToken hay transaction hash. Link Vendor:

```text
https://sepolia.etherscan.io/address/0xc09bdccbe092a6fee5ea5f63e3af80d279383e82
```

Link YourToken để tham khảo:

```text
https://sepolia.etherscan.io/address/0xdebed0e8bf87fec8bc916b6f25add72c623e3516
```

`/address/<địa_chỉ>` mở contract; `/tx/<hash>` mở một transaction. Địa chỉ contract và transaction hash là hai giá trị khác nhau.

Log đã nhận được báo `YourToken` **already verified**, tức đã verify từ trước. Với `Vendor`, lần đầu Etherscan từ chối do shared API key vượt giới hạn 3 request/giây. Lần thử tiếp theo đã vào `waiting for result...` nhưng Node `fetch` timeout khi polling Etherscan. Vì chưa có log `Vendor is now verified`, trạng thái cuối cần kiểm tra trực tiếp ở [trang code của Vendor](https://sepolia.etherscan.io/address/0xc09bdccbe092a6fee5ea5f63e3af80d279383e82#code). Nếu chưa verify, thử lại khi mạng ổn định hoặc cấu hình `ETHERSCAN_API_KEY` riêng trong `.env`.

## 12. Đưa frontend lên Vercel

Trước khi build bản Sepolia:

1. Đổi `targetNetworks` trong `packages/nextjs/scaffold.config.ts` sang `chains.sepolia`.
2. Kiểm tra địa chỉ `YourToken` và `Vendor` trong `deployedContracts.ts`.
3. Chạy từ thư mục project:

```powershell
yarn vercel
```

Đăng nhập nếu được hỏi và lưu URL Vercel trả về. Khi deploy production lại:

```powershell
yarn vercel --prod
```

Vercel URL của Challenge2 chưa được ghi trong workspace, nên hãy dùng URL thật từ lần deploy của bạn khi nộp. Vercel cần target chain đúng; nếu vẫn là `chains.hardhat`, frontend production sẽ trỏ về mạng local thay vì Sepolia.

## 13. Các lỗi đã gặp

| Thông báo | Nguyên nhân/ý nghĩa | Cách xử lý |
|---|---|---|
| `No contracts to compile` | Không có thay đổi Solidity cần compile; đây chỉ là thông báo. | Không phải lỗi. |
| `out of gas: gas required exceeds: 1574410` khi deploy Vendor | Deployer chỉ còn khoảng `0.001574410006851180 Sepolia ETH`; số dư chỉ cho phép ước lượng khoảng 1.57 triệu gas ở mức phí khi đó. | Nạp thêm Sepolia ETH vào đúng deployer rồi chạy lại. `YourToken` được reuse; lần deploy sau đã tạo Vendor. |
| `Max calls per sec rate limit reached (3/sec)` | Etherscan shared API key bị giới hạn tốc độ. | Đợi rồi thử lại hoặc đặt API key riêng trong `.env`. |
| Node `TypeError: fetch failed`, `UND_ERR_CONNECT_TIMEOUT` khi verify | Kết nối HTTPS tới Etherscan bị timeout lúc script polling trạng thái; không chứng minh source sai. | Kiểm tra code tab trên explorer, chờ mạng ổn rồi verify lại nếu chưa có source. |
| Vercel báo package `vercel` trong dependencies sẽ bị bỏ qua | Vercel CLI chạy riêng trên build machine; đây là thông báo, không phải lỗi ứng dụng. | Xem phần cuối log để tìm lỗi build thực sự nếu deployment thất bại. |
| Yarn `YN0002` về `react-native` | Dependency AsyncStorage native không được dùng trong frontend web nhưng yêu cầu peer `react-native`. | Đã gỡ `@react-native-async-storage/async-storage` khỏi Next.js và cập nhật lockfile. |
| Yarn `YN0060` về `@rocketh/node` | Peer dependency giữa một số package Hardhat không khớp phiên bản. | Yarn vẫn hoàn tất install; đây là warning riêng, không phải log lỗi build cuối cùng. Cần xem phần cuối log Vercel nếu build còn thất bại. |

## 14. Checklist

- [x] `YourToken` đã deploy lên Sepolia.
- [x] `Vendor` đã deploy lên Sepolia và có địa chỉ trong deployment artifacts.
- [x] `YourToken` đã verified theo log Etherscan.
- [ ] Xác nhận `Vendor` có source verified trên tab Code của Etherscan.
- [ ] Bật phần bán token và event bán trong frontend nếu cần hoàn thiện đầy đủ trải nghiệm buyback.
- [ ] Đổi frontend sang `chains.sepolia` trước khi deploy Vercel.
- [ ] Deploy frontend và lưu URL Vercel.
- [ ] Nộp Vendor address URL `/address/0xc09bdccbe092a6fee5ea5f63e3af80d279383e82` cùng demo URL trên SpeedRun Ethereum.

## 15. Từ vựng cần nhớ

- **ERC-20:** chuẩn token có số dư, chuyển token và cấp quyền.
- **Decimals/base units:** số nguyên blockchain lưu; GLD có 18 decimals.
- **Allowance:** lượng token mà một địa chỉ được phép chuyển thay cho chủ sở hữu.
- **`approve`:** chủ token cấp allowance cho Vendor.
- **`transferFrom`:** Vendor kéo token từ người bán dựa trên allowance.
- **Inventory:** GLD Vendor giữ để bán cho người mua.
- **Liquidity:** ETH Vendor có để trả cho người bán token.
- **Owner:** địa chỉ duy nhất được phép gọi hàm `onlyOwner`, ở đây là `withdraw`.
- **Verify:** công bố source/configuration khớp bytecode ở địa chỉ contract trên explorer.
- **Gas:** đơn vị đo lượng tính toán; phí trả bằng ETH trên chính chain đang dùng.
