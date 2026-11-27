# Hướng dẫn đầy đủ — SpeedRun Ethereum Challenge 1: Crowdfunding

Tài liệu này giải thích challenge Crowdfunding từ yêu cầu, Solidity contract, giao diện, đến deploy/verify trên Sepolia và nộp bài. Nội dung dựa trên project hiện có trong `Challenge1/challenge-crowdfunding` và các deployment đang được lưu trong workspace.

> Các lệnh bên dưới chạy từ thư mục `Challenge1/challenge-crowdfunding`. Không đưa private key, mật khẩu ví hoặc nội dung `.env` vào tài liệu hay repository.

## 1. Challenge yêu cầu làm gì?

Ta xây một dApp để nhiều ví cùng góp ETH vào một quỹ. Contract giữ tiền và áp dụng luật phân phối:

1. Mỗi người góp tiền được ghi nhận số tiền riêng.
2. Trước khi hết thời hạn, tiền nằm trong `CrowdFund`.
3. Sau thời hạn, bất kỳ ai cũng có thể gọi `execute()` để chốt kết quả.
4. Nếu quỹ đạt ngưỡng `1 ETH`, toàn bộ ETH được chuyển tới `FundingRecipient`.
5. Nếu chưa đạt ngưỡng, người góp được mở quyền rút lại phần tiền của mình.

Mục đích là để quy tắc giữ, chuyển hoặc hoàn tiền được thực thi bằng code công khai thay vì cần một người quản lý trung gian.

```text
Ví người góp ── góp ETH ──> CrowdFund
                              │
                      sau deadline: execute()
                        ┌─────┴─────┐
                 đạt 1 ETH       chưa đạt 1 ETH
                     │                 │
                     ▼                 ▼
         FundingRecipient nhận ETH   mở quyền withdraw()
```

## 2. Cấu trúc project

- `packages/hardhat/contracts/CrowdFund.sol`: contract chính, chứa luật góp, chốt quỹ và rút tiền.
- `packages/hardhat/contracts/FundingRecipient.sol`: contract nhận tiền khi chiến dịch thành công. Challenge yêu cầu không sửa file này.
- `packages/hardhat/deploy/00_deploy_funding_recipient.ts`: deploy recipient trước.
- `packages/hardhat/deploy/01_deploy_crowdfund.ts`: deploy `CrowdFund`, truyền địa chỉ recipient vào constructor.
- `packages/hardhat/test/CrowdFund.ts`: test các checkpoint.
- `packages/nextjs/app/crowdfund/`: giao diện góp tiền, xem trạng thái và gọi contract.
- `packages/nextjs/app/contributions/`: trang đọc các event góp tiền.
- `packages/nextjs/contracts/deployedContracts.ts`: ABI và địa chỉ các contract để frontend sử dụng; được cập nhật khi deploy, không nên sửa địa chỉ bằng tay.
- `packages/nextjs/scaffold.config.ts`: chọn mạng blockchain mà giao diện sẽ kết nối.

## 3. Các khái niệm Solidity cần hiểu

| Khái niệm | Ý nghĩa trong project |
|---|---|
| `msg.sender` | Địa chỉ ví đang gọi hàm. Đây là khóa để ghi nhận người góp hoặc xác định người rút. |
| `msg.value` | Lượng ETH gửi kèm transaction, tính bằng wei. `1 ETH = 10^18 wei`. |
| `payable` | Cho phép hàm nhận ETH. `contribute()` và `receive()` cần thuộc tính này. |
| `mapping(address => uint256)` | Bảng tra từ địa chỉ ví sang tổng số wei mà ví đó đã góp. |
| `event` | Log trên blockchain cho frontend hoặc dịch vụ khác theo dõi. Event không thay thế state trong contract. |
| `block.timestamp` | Thời gian của block hiện tại, tính bằng giây Unix. Contract dùng nó để so deadline. |
| `1 ether` | Cú pháp Solidity thuận tiện để biểu diễn `10^18 wei`. |
| `address(this).balance` | Tổng ETH hiện đang nằm ở địa chỉ contract. |

## 4. State của `CrowdFund`

Các biến quan trọng trong [CrowdFund.sol](challenge-crowdfunding/packages/hardhat/contracts/CrowdFund.sol):

```solidity
FundingRecipient public fundingRecipient;
mapping(address => uint256) public balances;
bool public openToWithdraw;
uint256 public deadline = block.timestamp + 30 seconds;
uint256 public constant threshold = 1 ether;
```

- `fundingRecipient` là địa chỉ contract nhận ETH ở nhánh thành công.
- `balances[user]` là tổng tiền địa chỉ `user` đã góp. Mapping được khai báo `public`, nên Solidity tự tạo hàm đọc `balances(address)`.
- `openToWithdraw` ban đầu là `false`; nó thành `true` khi `execute()` xác định quỹ chưa đạt ngưỡng.
- `deadline` được tính lúc deploy. Thời lượng 30 giây ngắn để challenge dễ thử; deploy lại sẽ tạo deadline mới.
- `threshold` là hằng số, không đổi sau deploy.

Contract cũng khai báo event và custom errors:

```solidity
event Contribution(address, uint256);
error NotOpenToWithdraw();
error WithdrawTransferFailed(address to, uint256 amount);
error TooEarly(uint256 deadline, uint256 currentTimestamp);
error AlreadyCompleted();
```

Custom error giúp giao dịch dừng với lý do cụ thể mà không cần lưu chuỗi thông báo dài. `AlreadyCompleted` được dùng bởi modifier `notCompleted`.

## 5. Từng hàm hoạt động như thế nào?

### 5.1 `constructor`

```solidity
constructor(address fundingRecipientAddress) {
    fundingRecipient = FundingRecipient(fundingRecipientAddress);
}
```

Khi deploy `CrowdFund`, script truyền địa chỉ `FundingRecipient` đã deploy trước. Ép kiểu địa chỉ sang `FundingRecipient` cho phép contract gọi `completed()` và `complete()` của contract kia.

### 5.2 `contribute()` — góp tiền

```solidity
function contribute() public payable notCompleted {
    balances[msg.sender] += msg.value;
    emit Contribution(msg.sender, msg.value);
}
```

1. Ví gửi transaction kèm ETH vì hàm là `payable`.
2. ETH được giữ tự nhiên tại địa chỉ `CrowdFund`.
3. `msg.sender` xác định ai góp; `msg.value` xác định số tiền.
4. Contract cộng tiền vào mapping, không ghi đè số tiền cũ.
5. Event `Contribution` được phát ra để trang `/contributions` tìm và hiển thị.

Modifier `notCompleted` chặn thao tác nếu recipient đã được đánh dấu hoàn thành.

### 5.3 `withdraw()` — rút tiền khi không đạt ngưỡng

```solidity
if (!openToWithdraw) revert NotOpenToWithdraw();

uint256 balance = balances[msg.sender];
balances[msg.sender] = 0;
(bool success,) = msg.sender.call{value: balance}("");
if (!success) revert WithdrawTransferFailed(msg.sender, balance);
```

- Chỉ mở sau khi có người gọi `execute()` quá deadline và contract thấy tổng ETH thấp hơn ngưỡng.
- Mỗi người chỉ rút theo `balances[msg.sender]`, không thể rút phần của người khác.
- Contract đặt số dư người dùng về `0` **trước** khi gửi ETH. Đây là thứ tự checks-effects-interactions: kiểm tra điều kiện, cập nhật state, rồi mới tương tác với ví nhận. Cách này ngăn callback trong lúc gửi ETH rút lặp lại cùng số dư.
- Nếu lời gọi gửi ETH thất bại, transaction revert; các thay đổi state trong transaction cũng được hoàn tác.

### 5.4 `execute()` — chốt chiến dịch

```solidity
if (block.timestamp <= deadline) revert TooEarly(deadline, block.timestamp);

if (address(this).balance >= threshold) {
    fundingRecipient.complete{value: address(this).balance}();
} else {
    openToWithdraw = true;
}
```

Hàm chỉ được gọi khi thời gian block đã **lớn hơn** `deadline`. Nếu vẫn còn trong deadline, custom error `TooEarly` được trả về.

Sau deadline, contract kiểm tra số ETH thực tế đang giữ:

- Đạt ít nhất `1 ETH`: gọi hàm payable `complete()` của `FundingRecipient` và gửi toàn bộ số dư qua transaction đó. Recipient đặt `completed = true`.
- Dưới `1 ETH`: đặt `openToWithdraw = true`; từng contributor có thể gọi `withdraw()`.

Không cần một admin cố định gọi hàm này; bất kỳ ví nào cũng có thể kích hoạt việc chốt sau deadline.

### 5.5 `receive()` — nhận ETH gửi trực tiếp

```solidity
receive() external payable {
    contribute();
}
```

`receive()` được gọi khi một ví gửi ETH trực tiếp tới contract mà không kèm calldata. Nó chuyển tiếp xử lý sang `contribute()`, nên số dư contributor và event vẫn được cập nhật.

### 5.6 `timeLeft()` — thời gian còn lại

```solidity
function timeLeft() public view returns (uint256) {
    return deadline > block.timestamp ? deadline - block.timestamp : 0;
}
```

Đây là hàm `view`: chỉ đọc dữ liệu, không ghi state và không cần transaction trả gas. Khi deadline đã qua, hàm trả `0` thay vì số âm.

### 5.7 Modifier `notCompleted`

Modifier kiểm tra `fundingRecipient.completed()`. Nếu đã hoàn thành, `contribute`, `withdraw`, và `execute` sẽ revert với `AlreadyCompleted`. Điều này chặn các thao tác tiếp theo sau khi recipient đã được kích hoạt.

## 6. Hai kết quả có thể xảy ra

| Trạng thái khi `execute()` chạy sau deadline | Việc contract làm | Việc người dùng làm tiếp |
|---|---|---|
| `address(this).balance >= 1 ETH` | Gửi toàn bộ ETH tới `FundingRecipient`; recipient đánh dấu `completed = true`. | Không còn góp, rút hoặc execute qua `CrowdFund`. |
| `address(this).balance < 1 ETH` | Đặt `openToWithdraw = true`. | Mỗi contributor gọi `withdraw()` để lấy lại số dư của chính mình. |

Điểm cần để ý khi đọc đúng code hiện tại: `contribute()` không kiểm tra `block.timestamp <= deadline`. Deadline chặn `execute()` chạy quá sớm, nhưng không tự động chặn góp tiền sau giờ đó. Việc chốt chỉ xảy ra khi ai đó gọi `execute()`. Đây là hành vi của implementation hiện tại; đừng nhầm nó với một quy tắc “tự đóng góp đúng tại deadline”.

`FundingRecipient.complete()` trong contract bài tập là hàm `public`. Nếu một tài khoản gọi trực tiếp hàm này trước, `completed` có thể thành `true`, khiến modifier của `CrowdFund` chặn các thao tác sau đó. Vì challenge yêu cầu không sửa `FundingRecipient.sol`, cần hiểu đây là giới hạn của contract mẫu, không phải thiết kế nên bê nguyên vào sản phẩm có tiền thật.

## 7. Giao diện Next.js gọi contract ra sao?

Trang chính `/crowdfund` lấy địa chỉ `CrowdFund` từ `useDeployedContractInfo`, rồi component `ContributeContractInteraction` dùng các hook Scaffold-ETH:

- `useScaffoldReadContract`: đọc `threshold`, `timeLeft`, số dư contributor và trạng thái `FundingRecipient.completed`.
- `useWatchBalance`: đọc ETH đang giữ tại hai contract.
- `useScaffoldWriteContract`: gửi các transaction `contribute`, `execute`, `withdraw`.
- `useScaffoldEventHistory` ở trang `/contributions`: đọc event `Contribution` và hiển thị địa chỉ người gửi cùng số ETH.

Giao diện hiện có nút góp `0.5 ETH` mỗi lần. Vì threshold là `1 ETH`, hai lần góp 0.5 ETH sẽ đủ ngưỡng nếu chưa ai khác tác động và số dư không bị thay đổi.

Khi frontend không thấy contract, kiểm tra đồng thời:

1. `deployedContracts.ts` có đúng địa chỉ và ABI.
2. Ví đang kết nối đúng chain.
3. `scaffold.config.ts` có `targetNetworks` là mạng frontend cần dùng. Trong workspace hiện tại file này đang đặt `chains.hardhat`; trước khi đưa frontend Sepolia lên Vercel, cần chuyển sang `chains.sepolia` rồi deploy lại giao diện.

## 8. Cài và chạy local

Project yêu cầu Node.js `>=22.10.0` và Yarn `4.13.0`. Từ thư mục project:

```powershell
cd C:/CQ23/BlockChain/SpeedrunETH/Challenge1/challenge-crowdfunding
yarn install
```

Mở ba terminal riêng:

**Terminal 1 — chạy blockchain Hardhat local:**

```powershell
yarn chain
```

Đây là blockchain giả lập trên máy, thường ở `http://127.0.0.1:8545`. ETH của mạng này là ETH giả để phát triển, không phải Sepolia ETH.

**Terminal 2 — compile và deploy lên local:**

```powershell
yarn deploy
```

Nếu muốn triển khai lại để có thời hạn 30 giây mới trong môi trường local:

```powershell
yarn deploy --reset
```

**Terminal 3 — chạy giao diện:**

```powershell
yarn start
```

Mở `http://localhost:3000`, kết nối burner wallet hoặc ví đang dùng local Hardhat. Có thể kiểm tra các thao tác trong trang `/crowdfund` và lịch sử `/contributions`.

Các lệnh hữu ích khác:

```powershell
yarn compile
yarn test
yarn test --grep "Checkpoint1"
yarn test --grep "Checkpoint2"
yarn test --grep "Checkpoint3"
yarn test --grep "Checkpoint4"
```

`yarn test` chạy trên blockchain giả lập; nó không deploy hay thay đổi contract trên Sepolia.

## 9. Chuẩn bị ví deploy và deploy lên Sepolia

### Tài khoản và cấu hình

- Dùng `yarn generate` nếu cần tạo tài khoản deploy mới; `yarn account` để xem địa chỉ/số dư.
- Đảm bảo ví deploy có Sepolia ETH để trả gas.
- Các cấu hình bí mật nằm trong `packages/hardhat/.env`. Có thể xem `.env.example` để biết tên biến cần thiết. Không commit `.env`, không dán private key hoặc mật khẩu vào chat.
- `hardhat.config.ts` đã khai báo mạng `sepolia`; lệnh có thể truyền `--network sepolia` trực tiếp.

### Deploy

```powershell
yarn deploy --network sepolia
```

Script deploy chạy theo thứ tự:

1. `00_deploy_funding_recipient.ts` deploy `FundingRecipient`.
2. `01_deploy_crowdfund.ts` lấy địa chỉ vừa deploy và truyền nó làm constructor argument cho `CrowdFund`.
3. Sau khi deploy, hệ thống cập nhật ABI/địa chỉ cho frontend trong `packages/nextjs/contracts/deployedContracts.ts`.

Hai địa chỉ Sepolia đang có trong deployment files:

| Contract | Địa chỉ Sepolia | Vai trò |
|---|---|---|
| `CrowdFund` | `0x16a2533a012c7a6a74a39f434067a1a1b35ab0dd` | Contract chính cần nhập khi submission yêu cầu contract của challenge. |
| `FundingRecipient` | `0x21cdaaca8f8e1cbd3b5c89828a371ed3f99097a7` | Contract phụ nhận tiền ở nhánh thành công. |

Sau deploy có thể kiểm tra địa chỉ bằng:

```powershell
yarn verify --network sepolia
```

Log đã nhận được cho deployment này báo `CrowdFund` **is now verified** và `FundingRecipient` **already verified**. Cả hai đều là kết quả xác minh thành công.

## 10. Địa chỉ contract và transaction hash khác nhau thế nào?

- **Contract address** nhận diện một contract đã được deploy. Địa chỉ có 20 byte, thường hiển thị 40 ký tự hex sau `0x`. Etherscan mở bằng `/address/<địa_chỉ>`.
- **Transaction hash** nhận diện một giao dịch cụ thể, dài 32 byte (64 ký tự hex sau `0x`). Etherscan mở bằng `/tx/<transaction_hash>`.

Link chính xác để xem contract Crowdfunding chính:

```text
https://sepolia.etherscan.io/address/0x16a2533a012c7a6a74a39f434067a1a1b35ab0dd
```

Link contract phụ, nếu cần xem riêng `FundingRecipient`:

```text
https://sepolia.etherscan.io/address/0x21cdaaca8f8e1cbd3b5c89828a371ed3f99097a7
```

Review trước đó báo `/tx/0x21cda... is not a valid address` vì một **địa chỉ contract** đã bị đặt dưới đường dẫn **transaction**. Để nộp challenge Crowdfunding, dùng địa chỉ `CrowdFund` ở link đầu tiên; không dùng `/tx/0x21c...` làm link contract. Nếu cần trang transaction deploy, lấy transaction hash trong receipt của deployment; không thay hash bằng địa chỉ contract.

## 11. Đưa frontend lên Vercel và nộp challenge

Trước khi deploy frontend, đặt `targetNetworks` trong `packages/nextjs/scaffold.config.ts` thành `chains.sepolia`, rồi kiểm tra `deployedContracts.ts` đang chứa deployment Sepolia. Sau đó từ thư mục project chạy:

```powershell
yarn vercel
```

Đăng nhập/chọn project theo hướng dẫn Vercel. Sau lần đầu, có thể cập nhật production bằng:

```powershell
yarn vercel --prod
```

Vercel sẽ trả về URL frontend. Workspace hiện không ghi lại URL Vercel của Challenge1, vì vậy hãy dùng URL thực do Vercel cung cấp, không điền URL của Challenge0.

Khi submission SpeedRun Ethereum yêu cầu:

- **Contract/Etherscan:** dùng URL `/address/` của `CrowdFund` ở mục 10.
- **Demo:** dùng URL Vercel thực tế của giao diện Challenge1.

Mở từng URL trong trình duyệt để chắc chắn explorer mở đúng contract và demo tải được, sau đó sửa submission hiện có và bấm **resubmit**.

## 12. Lỗi đã gặp và cách hiểu

| Thông báo | Ý nghĩa | Cách xử lý |
|---|---|---|
| `.../tx/0x21cda... is not a valid address` | Địa chỉ `FundingRecipient` được đặt trong trang transaction. | Submission cần contract chính: dùng `https://sepolia.etherscan.io/address/0x16a2533a012c7a6a74a39f434067a1a1b35ab0dd`. |
| `already verified: FundingRecipient` | Contract đã verify trên Etherscan từ trước. | Thành công bình thường; không cần verify lại contract đó. |
| `Using shared Etherscan API key (rate-limited)` | Script đang dùng API key dùng chung, có thể bị giới hạn tốc độ. | Đây là thông báo, không tự nó có nghĩa verify thất bại. |
| `Module not found: humanize-duration` khi build Next.js | Component import package để đổi số giây thành thời lượng dễ đọc, nhưng package bị thiếu trong dependency của frontend. | Khai báo `humanize-duration` và `@types/humanize-duration` trong `packages/nextjs/package.json`, rồi cài dependency và build lại. |
| `TooEarly(deadline, currentTimestamp)` | `execute()` được gọi khi timestamp block chưa vượt deadline. | Đợi deadline qua rồi gọi lại; trên local có thể deploy mới để reset timer. |
| `NotOpenToWithdraw()` | Chiến dịch chưa mở nhánh hoàn tiền. | Sau deadline, cần gọi `execute()` và để contract xác nhận số dư dưới threshold trước. |

## 13. Checklist trước khi kết thúc

- [ ] Compile contract thành công.
- [ ] Chạy test/checkpoint trên local và kiểm tra nhánh thành công lẫn hoàn tiền.
- [ ] Deploy Sepolia, lưu lại địa chỉ đúng của cả hai contract.
- [x] `CrowdFund` Sepolia đã được verify; `FundingRecipient` báo đã verify từ trước.
- [ ] Frontend đặt `targetNetworks` thành Sepolia, dùng đúng ABI/địa chỉ và được deploy lên Vercel.
- [ ] Demo URL trong submission là URL Vercel của Challenge1.
- [ ] Contract URL trong submission là `/address/0x16a2533a012c7a6a74a39f434067a1a1b35ab0dd`, không phải `/tx/...`.
- [ ] Bấm resubmit và xem lại kết quả review.

## 14. Từ vựng cần nhớ

- **Contribution:** khoản ETH một ví gửi vào quỹ.
- **Threshold:** ngưỡng ETH tối thiểu để chiến dịch được xem là thành công.
- **Deadline:** thời điểm sau đó có thể chốt kết quả.
- **Refund:** khoản contributor rút lại khi chiến dịch không đạt ngưỡng.
- **Recipient:** contract nhận toàn bộ tiền khi chiến dịch thành công.
- **ABI:** mô tả hàm/event để frontend biết cách gọi và đọc contract.
- **Deploy:** tạo contract trên một blockchain và nhận về contract address.
- **Verify:** công khai source/configuration khớp với bytecode ở contract address trên explorer.
- **Gas:** đơn vị tính toán cho transaction; phí gas được thanh toán bằng ETH của đúng mạng đang dùng.
