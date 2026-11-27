# Hướng dẫn đầy đủ — SpeedRun Ethereum Challenge 4: DEX

Tài liệu này giải thích challenge DEX, vai trò của token Balloons, cách pool định giá và xử lý swap/liquidity, quy trình chạy local, deploy/verify Sepolia và những lỗi đã gặp. Các lệnh chạy từ thư mục Challenge4/challenge-dex. Không đưa private key, mật khẩu ví hoặc nội dung .env lên GitHub.

## 1. Challenge yêu cầu gì?

Challenge xây một sàn giao dịch phi tập trung đơn giản giữa ETH và token ERC-20 Balloons (BAL). Pool giữ dự trữ của cả hai tài sản. Người dùng đổi ETH lấy BAL, đổi BAL lấy ETH, hoặc gửi/rút thanh khoản để nhận phần chia sẻ của pool.

| Contract | Vai trò |
|---|---|
| Balloons | Token ERC-20 tên Balloons, ký hiệu BAL; constructor tạo 1,000 BAL cho ví deploy. |
| DEX | Contract của sàn: giữ dự trữ ETH/BAL, tính giá, thực hiện swap và quản lý phần thanh khoản của mỗi ví. |

Vì vậy khi biểu mẫu yêu cầu contract của challenge DEX, địa chỉ cần nộp là DEX. Balloons chỉ là token mà DEX sử dụng.

## 2. Cấu trúc project

- packages/hardhat/contracts/Balloons.sol: token ERC-20 mẫu. Challenge không yêu cầu sửa.
- packages/hardhat/contracts/DEX.sol: phần lời giải của challenge.
- packages/hardhat/deploy/00_deploy_dex.ts: deploy Balloons rồi DEX, sau đó chuyển BAL tới frontend address.
- packages/hardhat/test/DEX.ts: test theo checkpoint.
- packages/nextjs/app/dex/page.tsx: giao diện swap và quản lý pool.
- packages/nextjs/app/events/page.tsx: đọc sự kiện từ DEX.
- packages/nextjs/contracts/deployedContracts.ts: ABI và địa chỉ được sinh/cập nhật sau deploy.
- packages/nextjs/scaffold.config.ts: cấu hình mạng mà frontend sử dụng; hiện targetNetworks là Sepolia.

## 3. ERC-20 và đơn vị

Balloons dùng chuẩn ERC-20 của OpenZeppelin. Token có 18 chữ số thập phân:

~~~text
1 BAL = 1,000,000,000,000,000,000 base units = 10^18
1 ETH = 1,000,000,000,000,000,000 wei = 10^18
~~~

Contract lưu số nguyên base units; vì vậy nếu gọi hàm từ Debug Contracts, các tham số uint256 thường cần nhập số đã nhân 10^18. Giao diện DEX có thể tự đổi số người dùng nhập sang base units.

Khi DEX cần kéo token từ ví người dùng, ví đó phải gọi Balloons.approve(địa chỉ DEX, số_token) trước. Approve chỉ tạo allowance; nó chưa chuyển token. Sau đó DEX mới gọi transferFrom để lấy token.

## 4. Dự trữ ban đầu và init()

State chính của DEX:

- token: địa chỉ contract ERC-20 liên kết với pool.
- totalLiquidity: tổng số LP share đã phát hành.
- liquidity[address]: số LP share thuộc từng địa chỉ.

init(tokens) nhận ETH qua msg.value và token qua transferFrom. Contract chỉ cho khởi tạo khi totalLiquidity còn bằng 0, rồi:

1. Lấy số dư ETH sau khi ETH của transaction đã vào contract.
2. Gán số ETH đó làm totalLiquidity ban đầu và LP share của người khởi tạo.
3. Kéo tokens BAL đã được approve vào pool.

Ví dụ nạp 5 ETH và 5 BAL sẽ tạo lượng LP ban đầu tương đương 5 ETH base units cho người khởi tạo. Lần gọi init tiếp theo sẽ revert DexAlreadyInitialized.

## 5. Cách price() tính giá

Pool dùng công thức constant-product AMM. Gọi:

- xInput: số lượng tài sản người dùng đưa vào.
- xReserves: dự trữ tài sản đầu vào trước swap.
- yReserves: dự trữ tài sản đầu ra trước swap.
- yOutput: lượng tài sản đầu ra.

~~~text
x * y ≈ k

xInputWithFee = xInput * 997
yOutput = (xInputWithFee * yReserves)
          / (xReserves * 1000 + xInputWithFee)
~~~

Hệ số 997/1000 giữ lại phí 0.3% trong pool. Phần phí giúp giá trượt ít hơn về phía người bán và tăng dự trữ của liquidity pool. Vì có phí và phép chia số nguyên, tích dự trữ thực tế có thể tăng nhẹ thay vì giữ đúng bằng nhau sau mỗi swap.

Ví dụ với 5 ETH và 5 BAL trong pool, swap 1 ETH cho ra khoảng 0.8312489578 BAL trước các điều chỉnh do dự trữ thực tế. Lượng nhận được thấp hơn tỷ giá 1:1 vì swap chịu phí và làm thay đổi tỷ lệ dự trữ. Swap càng lớn so với pool thì slippage càng cao.

## 6. Đổi ETH lấy BAL: ethToToken()

Trình tự trong DEX:

1. Revert InvalidEthAmount nếu người dùng không gửi ETH.
2. Tính dự trữ ETH trước transaction bằng address(this).balance - msg.value. Trừ msg.value là cần thiết vì số ETH vừa gửi đã nằm trong balance khi hàm chạy.
3. Đọc dự trữ BAL hiện tại.
4. Gọi price(msg.value, ethReserve, tokenReserve).
5. Chuyển BAL đầu ra cho người dùng và phát EthToTokenSwap.

## 7. Đổi BAL lấy ETH: tokenToEth()

Trình tự:

1. Revert InvalidTokenAmount nếu số BAL đầu vào bằng 0.
2. Kiểm tra ví có đủ BAL và đã approve đủ allowance; nếu thiếu, revert với lỗi tương ứng.
3. Đọc dự trữ BAL và ETH, rồi tính ETH đầu ra bằng price().
4. DEX kéo BAL vào bằng transferFrom, gửi ETH cho người dùng bằng call.
5. Nếu việc gửi ETH thất bại, revert EthTransferFailed; nếu thành công, phát TokenToEthSwap.

Các thao tác trong một transaction có tính nguyên tử: nếu bước gửi ETH thất bại thì thay đổi token trước đó cũng bị hoàn tác.

## 8. Thêm và rút thanh khoản

### deposit()

Người gửi cung cấp thêm ETH cùng tỷ lệ token tương ứng với pool. Hàm:

- yêu cầu có ETH;
- dùng dự trữ trước khi nhận ETH mới để tính lượng BAL cần nạp;
- tính LP share mới theo tỷ lệ msg.value * totalLiquidity / ethReserve;
- kiểm tra balance và allowance BAL;
- cập nhật liquidity, totalLiquidity, kéo token vào pool và phát LiquidityProvided.

Phần token có cộng 1 sau phép chia để tránh sai số làm tròn khiến nạp thiếu một base unit.

### withdraw()

Người rút chỉ có thể rút tối đa số LP share thuộc ví mình. DEX tính hai tài sản theo tỷ lệ:

~~~text
ETH nhận = LP share rút * dự trữ ETH / totalLiquidity
BAL nhận = LP share rút * dự trữ BAL / totalLiquidity
~~~

Sau đó giảm LP share và totalLiquidity, gửi ETH và BAL cho người rút, rồi phát LiquidityRemoved. Nếu yêu cầu nhiều LP share hơn số dư, hàm revert InsufficientLiquidity.

## 9. Các lỗi và sự kiện

| Tên | Ý nghĩa |
|---|---|
| DexAlreadyInitialized | Pool đã được khởi tạo trước đó. |
| TokenTransferFailed | ERC-20 báo chuyển token không thành công. |
| InvalidEthAmount | Hàm cần ETH nhưng transaction gửi 0. |
| InvalidTokenAmount | Swap token nhận lượng BAL đầu vào bằng 0. |
| InsufficientTokenBalance | Ví không có đủ BAL. |
| InsufficientTokenAllowance | Ví chưa approve DEX đủ BAL. |
| EthTransferFailed | DEX không gửi ETH cho người nhận được. |
| InsufficientLiquidity | Ví yêu cầu rút nhiều LP share hơn số đang sở hữu. |
| EthToTokenSwap / TokenToEthSwap | Ghi lại swap, người swap, lượng vào và lượng ra. |
| LiquidityProvided / LiquidityRemoved | Ghi lại việc gửi hoặc rút LP share và tài sản. |

## 10. Chạy local

Cài dependency một lần:

~~~powershell
yarn install
~~~

Mở ba terminal tại thư mục project:

**Terminal 1 — blockchain local**

~~~powershell
yarn chain
~~~

**Terminal 2 — deploy local contracts**

~~~powershell
yarn deploy
~~~

**Terminal 3 — frontend**

~~~powershell
yarn start
~~~

Mở http://localhost:3000. Test theo checkpoint hoặc chạy toàn bộ bằng:

~~~powershell
yarn test
yarn test --grep "Checkpoint2"
yarn test --grep "Checkpoint3"
yarn test --grep "Checkpoint4"
yarn test --grep "Checkpoint5"
~~~

Các lệnh trên là hướng dẫn chạy; tài liệu này không khẳng định đã chạy test trong lần cập nhật này.

## 11. Deploy và verify trên Sepolia

### Deploy

Đảm bảo deployer đã có đủ Sepolia ETH cho gas. Deploy script lần lượt:

1. Deploy Balloons; ví deploy nhận 1,000 BAL.
2. Deploy DEX với địa chỉ Balloons truyền vào constructor.
3. Chuyển 10 BAL đến frontendAddress trong deploy script.
4. Phần approve/init pool hiện đang comment, nên deploy script hiện không tự nạp thanh khoản ban đầu.

Chạy:

~~~powershell
yarn deploy --network sepolia
~~~

Nếu transaction deploy Balloons thành công nhưng DEX báo out of gas, kiểm tra số dư deployer. Trong lần deploy đã gặp, sau khi Balloons được tạo, ví còn 0.006574346 ETH; gas ước tính cho DEX khoảng 6.65 triệu, gần 0.00665 ETH ở mức phí khi đó, chưa kể transaction tiếp theo. Vì vậy RPC báo out of gas do số dư không đủ trả gas, không phải do contract DEX cần sửa. Nạp thêm Sepolia ETH rồi chạy lại lệnh không có --reset; deployment đã ghi nhận sẽ được dùng lại.

### Khởi tạo pool

DEX hiện đã deploy và verify, nhưng deploy script chưa gọi init(). Trạng thái đọc từ Sepolia khi tài liệu được tạo là totalLiquidity = 0, số dư ETH = 0 và số dư BAL trong DEX = 0; pool chưa có thanh khoản nên chưa thể swap.

Để khởi tạo pool 5 ETH + 5 BAL, từ cùng một ví có tối thiểu 5 ETH Sepolia và 5 BAL:

1. Gọi Balloons.approve với spender là địa chỉ DEX và allowance tối thiểu 5 BAL.
2. Gọi DEX.init với tokens = 5 BAL, đồng thời gửi msg.value = 5 ETH.

Trong Debug Contracts, nhập lượng base units tương ứng: 5 * 10^18. Nếu dùng giao diện tự đổi đơn vị thì nhập số token/ETH theo định dạng mà giao diện yêu cầu. Pool chỉ được init một lần.

### Verify

~~~powershell
yarn verify --network sepolia
~~~

Thông báo already verified cho Balloons là bình thường. Theo output hiện tại, DEX được verify thành công. Nếu shared Etherscan API báo rate limit, đợi rồi thử lại hoặc cấu hình ETHERSCAN_API_KEY riêng trong .env cục bộ.

## 12. Deployment hiện tại và địa chỉ cần nộp

| Contract | Địa chỉ Sepolia | Explorer |
|---|---|---|
| Balloons | 0xecd4ce131fa175cb853c2b792efb4abe798320cf | [Balloons trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0xecd4ce131fa175cb853c2b792efb4abe798320cf) |
| DEX | 0xa4a1e8251a9903f0a09cd0d7436563e3abaf400f | [DEX trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0xa4a1e8251a9903f0a09cd0d7436563e3abaf400f) |

Địa chỉ để nộp lời giải DEX là **DEX: 0xa4a1e8251a9903f0a09cd0d7436563e3abaf400f**. Balloons là contract token hỗ trợ. Review trước đó báo lỗi vì địa chỉ được đưa vào là Balloons, trong khi hệ thống cần mã nguồn DEX.sol. Dùng URL Etherscan dạng /address/ kèm địa chỉ contract; /tx/ dành cho transaction hash.

Nếu biểu mẫu yêu cầu link ứng dụng, dùng URL frontend Vercel. Link Etherscan ở trên là link contract, không thay thế URL frontend.

## 13. Giới hạn của DEX mẫu

Đây là contract phục vụ học AMM, không phải DEX production. Nó chưa có tham số min amount out/deadline cho mỗi swap, nên người dùng không thể giới hạn slippage trong transaction. Trước khi dùng cho tài sản thật cần bổ sung kiểm soát slippage, kiểm thử bảo mật và rà soát các giả định về token, thanh khoản và phí.
