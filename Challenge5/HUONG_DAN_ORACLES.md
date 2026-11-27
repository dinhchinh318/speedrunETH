# Hướng dẫn đầy đủ — SpeedRun Ethereum Challenge 5: Oracles

Tài liệu này giải thích bài toán oracle, ba kiến trúc trong challenge, luồng hoạt động của các contract, cách chạy/deploy/verify và các lỗi đã gặp. Nội dung phản ánh source hiện tại trong Challenge5/challenge-oracles và deployment Sepolia đang lưu trong project. Các lệnh chạy từ thư mục challenge-oracles. Không đưa private key, mật khẩu ví hoặc nội dung .env lên GitHub.

## 1. Oracle giải quyết vấn đề gì?

Smart contract chỉ đọc được dữ liệu on-chain. Giá ETH/USD, kết quả trận đấu hoặc sự kiện ngoài đời không tự xuất hiện trong Ethereum. Oracle là cách đưa dữ liệu bên ngoài vào blockchain, nhưng contract cần có cách đánh giá độ mới và mức độ đáng tin của dữ liệu đó.

Challenge thực hiện ba cách tiếp cận khác nhau:

| Kiến trúc | Cách lấy đồng thuận | Đánh đổi chính |
|---|---|---|
| Whitelist Oracle | Chủ sở hữu quản lý một nhóm nguồn được tin cậy; contract lấy median giá mới. | Đơn giản và nhanh nhưng phụ thuộc vào quyền quản lý nguồn. |
| Staking Oracle | Node khóa ORA, báo giá theo từng bucket; node có thể nhận thưởng hoặc bị phạt. | Tạo động lực kinh tế, nhưng cần vốn và nhiều logic hơn. |
| Optimistic Oracle | Một bên đưa ra khẳng định, bên khác đề xuất kết quả; người khác có thể dispute. | Dùng được cho câu hỏi nhiều loại, nhưng phải chờ thời gian và xử lý tranh chấp. |

## 2. Các contract và quan hệ giữa chúng

- packages/hardhat/contracts/00_Whitelist/SimpleOracle.sol: lưu một giá và timestamp cập nhật.
- packages/hardhat/contracts/00_Whitelist/WhitelistOracle.sol: quản lý danh sách nguồn giá và lấy median.
- packages/hardhat/contracts/01_Staking/OracleToken.sol: ERC-20 ORA, dùng làm token stake và trả thưởng.
- packages/hardhat/contracts/01_Staking/StakingOracle.sol: đăng ký node, nhận báo giá, tính median theo bucket, thưởng và slash.
- packages/hardhat/contracts/02_Optimistic/OptimisticOracle.sol: lưu assertion, proposal, dispute, settlement và claim.
- packages/hardhat/contracts/02_Optimistic/Decider.sol: gọi OptimisticOracle để chốt kết quả của assertion bị dispute.
- packages/hardhat/contracts/utils/StatisticsUtils.sol: sắp xếp mảng và tính median.

Luồng deploy hiện tại:

~~~text
WhitelistOracle

ORA token ──> StakingOracle
     └──────── quyền mint ORA được chuyển cho StakingOracle

OptimisticOracle <──> Decider
   lưu địa chỉ Decider      gọi settleAssertion()
~~~

## 3. Whitelist Oracle

### SimpleOracle

Mỗi SimpleOracle giữ ba dữ liệu: price, timestamp và owner. Khi gọi setPrice(newPrice), contract cập nhật giá, lưu block.timestamp và phát PriceUpdated. Hàm getPrice() trả lại giá cùng timestamp để WhitelistOracle kiểm tra độ mới.

### WhitelistOracle tổng hợp nguồn

WhitelistOracle giữ một mảng SimpleOracle:

- addOracle(owner) tạo một SimpleOracle mới và thêm vào mảng.
- removeOracle(index) xóa nguồn bằng swap-and-pop; thứ tự các nguồn còn lại có thể thay đổi.
- getPrice() lấy giá từ từng nguồn, chỉ giữ báo cáo có timestamp trong 24 giây gần nhất, sắp xếp và trả median.
- getActiveOracleNodes() trả danh sách địa chỉ có dữ liệu còn mới.

Median ít bị ảnh hưởng bởi một nguồn báo giá quá lệch so với phép lấy trung bình đơn giản. Với số báo cáo chẵn, StatisticsUtils lấy trung bình hai giá ở giữa.

### Quyền truy cập hiện tại

Trong source workspace, kiểm tra owner trong modifier onlyOwner của cả SimpleOracle và WhitelistOracle đang bị comment. Vì vậy các hàm setPrice/addOracle/removeOracle hiện không thực sự giới hạn người gọi. Đây là khác biệt quan trọng giữa mô hình whitelist mong muốn và source đang deploy; không coi contract hiện tại là một hệ thống whitelist an toàn cho tài sản thật nếu chưa bật lại kiểm tra quyền và deploy lại.

## 4. Staking Oracle và ORA

### Token ORA

ORA kế thừa ERC-20 và Ownable:

- Tên token là Oracle Token, ký hiệu ORA, có 18 decimals.
- Constructor mint 1,000,000,000,000 ORA cho deployer.
- buy() hoặc gửi ETH trực tiếp mint ORA theo tỷ lệ cố định 1 ETH = 200 ORA.
- mint(to, amount) chỉ owner mới gọi được; burn(amount) đốt ORA của người gọi.

Deploy script chuyển ownership của ORA sang StakingOracle để contract có thể mint phần thưởng cho node.

### Đăng ký và báo giá của node

1. Ví node cần approve StakingOracle trên ORA để cấp allowance.
2. Gọi registerNode(amount) với tối thiểu 100 ORA. Contract kéo token vào và đánh dấu node active.
3. Node gọi reportPrice(price) tối đa một lần trong mỗi bucket. Giá 0 bị từ chối.
4. Mỗi bucket dài 24 block; getCurrentBucketNumber() dùng block.number / 24 + 1.
5. Sau khi bucket kết thúc, bất kỳ ai có thể gọi recordBucketMedian(bucketNumber). Contract sắp xếp các báo cáo của bucket và lưu median.

### Thưởng, inactivity và slashing

- Mỗi báo cáo được ghi nhận vào reportCount. Node gọi claimReward() để nhận 1 ORA cho mỗi báo cáo chưa nhận; StakingOracle mint thông qua quyền owner của ORA.
- getEffectiveStake() giảm stake hiệu dụng 1 ORA cho mỗi bucket node bỏ lỡ, nhưng không giảm stake dưới 0.
- Báo cáo lệch hơn 10% so với median có thể bị slash sau khi median của bucket đã được ghi nhận. Mức phạt tối đa là 100 ORA, nhưng không vượt stake còn lại.
- Người gọi slashNode nhận 10% khoản phạt. Nếu stake node về 0, node bị gỡ khỏi danh sách.
- Node chỉ có thể exitNode sau khi qua hai bucket kể từ lần báo cáo cuối; contract trả lại effective stake.

## 5. Optimistic Oracle

OptimisticOracle xử lý câu hỏi có kết quả true/false. Assertion lưu người khởi tạo, người đề xuất, người dispute, phần thưởng, bond, thời gian và trạng thái.

### Vòng đời assertion

1. **assertEvent(description, startTime, endTime)**: người khởi tạo gửi reward ETH lớn hơn 0. Nếu startTime bằng 0, dùng thời điểm hiện tại; nếu endTime bằng 0, mặc định bằng startTime + 3 phút. Cửa sổ assertion phải dài tối thiểu 3 phút. Bond của proposal bằng 2 lần reward.
2. **proposeOutcome(id, outcome)**: proposer gửi đúng bond và đưa ra kết quả true/false trong thời gian cho phép. Khi proposal được chấp nhận, dispute window mới bắt đầu trong 3 phút.
3. **disputeOutcome(id)**: người bất đồng gửi bond bằng bond của proposal trong dispute window. Mỗi assertion chỉ nhận một dispute.
4. Nếu không ai dispute trước hạn, gọi **claimUndisputedReward(id)**. Proposer được nhận reward ban đầu cộng bond của mình; assertion được đánh dấu settled.
5. Nếu assertion bị dispute, Decider gọi **settleDispute(id, kết_quả_đúng)**. OptimisticOracle xác định proposer hay disputer là người thắng.
6. Sau settlement, gọi **claimDisputedReward(id)**. Decider nhận khoản bond của dispute; người thắng nhận reward cộng bond của proposer.
7. Nếu assertion hết hạn mà chưa có proposal, gọi **claimRefund(id)** để hoàn reward cho asserter.

Các hàm view getState() và getResolution() cho biết assertion đang ở trạng thái nào và kết quả đã được chốt ra sao.

### Vai trò của Decider

Deploy script dự đoán địa chỉ Decider từ nonce của deployer. Nó deploy OptimisticOracle với địa chỉ dự đoán trước, rồi deploy Decider để địa chỉ thực tế khớp. Decider lưu địa chỉ OptimisticOracle và chuyển lời gọi settleDispute thành settleAssertion trên oracle.

Trong source hiện tại, settleDispute cho phép bất kỳ ai gọi và truyền kết quả true/false. Đây là decider đơn giản để minh họa luồng tranh chấp; một ứng dụng thực tế cần một cơ chế xác định kết quả đáng tin cậy.

## 6. Chạy local và chạy test

Cài dependency tại thư mục challenge:

~~~powershell
yarn install
~~~

Mở ba terminal riêng:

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

Mở http://localhost:3000. Các lệnh test:

~~~powershell
yarn test
yarn test --grep "Checkpoint1"
yarn test --grep "Checkpoint2"
yarn test --grep "Checkpoint4"
~~~

Đây là các lệnh để tự kiểm tra từng phần; tài liệu này không khẳng định đã chạy test trong lần cập nhật này.

## 7. Deploy lên Sepolia

Trước khi deploy, cần có Sepolia ETH trong ví deployer để trả gas. Chạy từ thư mục challenge-oracles:

~~~powershell
yarn deploy --network sepolia
~~~

Thứ tự deploy scripts:

1. 00_deploy_whitelist.ts deploy WhitelistOracle.
2. 01_deploy_staking.ts deploy ORA, deploy StakingOracle rồi chuyển quyền owner ORA cho StakingOracle.
3. 02_deploy_optimistic.ts deploy OptimisticOracle và Decider theo địa chỉ nonce đã tính trước.

Script Whitelist chỉ tạo các SimpleOracle và đặt giá ban đầu trên local network; trên Sepolia phần setup đó bị bỏ qua. Vì thế deploy WhitelistOracle không tự tạo các nguồn giá trên testnet.

### Lỗi gas gặp khi deploy lần đầu

Lần đầu WhitelistOracle được deploy thành công, nhưng bước tạo ORA báo:

~~~text
out of gas: gas required exceeds: 4611255
~~~

Sau giao dịch WhitelistOracle, deployer còn 0.004611255 ETH, tương ứng khoảng 4,611,255 gas ở mức phí gần 1 gwei. ORA cần khoảng 5.02 triệu gas ở thời điểm đó, nên ví không đủ trả gas cho giao dịch kế tiếp. Đây là thiếu Sepolia ETH sau contract đầu tiên, không phải lỗi biên dịch Solidity. Nạp thêm testnet ETH rồi chạy lại deploy; contract đã được ghi nhận sẽ được tái sử dụng.

## 8. Verify và link nộp

Verify contracts:

~~~powershell
yarn verify --network sepolia
~~~

Thông báo already verified cho một contract là bình thường nếu source của nó đã được xác minh. Output hiện tại cho thấy Decider, ORA, OptimisticOracle, StakingOracle và WhitelistOracle đã verified.

Challenge yêu cầu lấy URL Etherscan của optimistic oracle đã deploy. Nếu biểu mẫu chỉ có một ô contract URL, dùng **OptimisticOracle**. Decider là contract hỗ trợ settlement; nếu biểu mẫu cho thêm địa chỉ phụ thì có thể cung cấp cả Decider. Không dùng ORA, StakingOracle hoặc WhitelistOracle thay cho OptimisticOracle.

| Contract | Địa chỉ Sepolia | Link |
|---|---|---|
| OptimisticOracle — link chính để nộp | 0xb5de92e552b12ffef05940a49f7393ff5767c837 | [Mở OptimisticOracle trên Etherscan](https://sepolia.etherscan.io/address/0xb5de92e552b12ffef05940a49f7393ff5767c837) |
| Decider — contract hỗ trợ | 0x1676b4b2b16d24bfa353e2d7c0ada84e9632efcf | [Mở Decider trên Etherscan](https://sepolia.etherscan.io/address/0x1676b4b2b16d24bfa353e2d7c0ada84e9632efcf) |
| ORA | 0x52f9067b5fa3fd729c85cd6dbd4d07492f822573 | [Mở ORA trên Etherscan](https://sepolia.etherscan.io/address/0x52f9067b5fa3fd729c85cd6dbd4d07492f822573) |
| StakingOracle | 0x19d2866d1fad0989f4d48dcf084630a5340a6f93 | [Mở StakingOracle trên Etherscan](https://sepolia.etherscan.io/address/0x19d2866d1fad0989f4d48dcf084630a5340a6f93) |
| WhitelistOracle | 0x4573cc94ad2c8bbb820ee8f4231ad09bcf2cd86f | [Mở WhitelistOracle trên Etherscan](https://sepolia.etherscan.io/address/0x4573cc94ad2c8bbb820ee8f4231ad09bcf2cd86f) |

URL contract dùng đường dẫn /address/ kèm địa chỉ; /tx/ là dành cho transaction hash. Hướng dẫn chính thức nằm ở [Oracles Challenge — Checkpoint 10](https://speedrunethereum.com/challenge/oracles).

## 9. Trạng thái on-chain hiện tại

Các contract đã được deploy và verify, nhưng deployment không tự khởi tạo mọi nguồn dữ liệu hoặc node:

- WhitelistOracle hiện có 0 nguồn đang hoạt động trên Sepolia.
- StakingOracle hiện chưa có node đăng ký.
- OptimisticOracle chưa có assertion nào; nextAssertionId đang là 1.
- ORA owner hiện là StakingOracle; OptimisticOracle đang tham chiếu đúng Decider.

Để sử dụng whitelist oracle, cần thêm SimpleOracle và cập nhật giá. Để dùng staking oracle, cần cấp ORA cho node, approve rồi stake tối thiểu 100 ORA. Optimistic Oracle có thể tạo assertion ngay khi người gọi gửi reward ETH theo yêu cầu.

## 10. Giới hạn và lưu ý bảo mật

Ba kiến trúc trong bài là mô hình học tập:

- Whitelist cần bảo vệ quyền quản lý nguồn. Trong source hiện tại các kiểm tra onlyOwner của SimpleOracle và WhitelistOracle đang bị comment.
- Staking dựa trên giả định stake, bucket, thưởng và phạt đủ để tạo động lực trung thực; tham số cần phân tích kỹ trước khi dùng thật.
- OptimisticOracle chỉ đáng tin nếu quá trình dispute và Decider đưa ra kết quả đáng tin. Decider hiện cho phép người gọi chọn kết quả khi settleDispute, nên không phù hợp cho tài sản thật nếu không thay bằng cơ chế phân xử an toàn hơn.

Trước khi dùng tài sản thật cần bật access control, bổ sung giới hạn phù hợp và đánh giá bảo mật độc lập.
