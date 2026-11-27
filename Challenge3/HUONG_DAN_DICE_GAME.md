# Hướng dẫn đầy đủ — SpeedRun Ethereum Challenge 3: Dice Game

Tài liệu này giải thích cách challenge hoạt động, vai trò của từng contract, cách RiggedRoll dự đoán kết quả, cách chạy/deploy/verify và các lỗi đã gặp trong project hiện tại. Các lệnh chạy từ thư mục Challenge3/challenge-dice-game. Không đưa private key, mật khẩu ví hoặc nội dung .env lên GitHub.

## 1. Challenge này yêu cầu làm gì?

DiceGame là trò chơi nhận ETH để quay xúc xắc. Nếu kết quả là 0 đến 5, người chơi thắng phần thưởng đang có trong contract. Nhiệm vụ là viết contract thứ hai, RiggedRoll, tính trước kết quả mà DiceGame sắp dùng rồi chỉ gọi quay khi kết quả thắng.

Đây là bài học về **pseudo-randomness không an toàn trên blockchain**. Mọi node Ethereum xử lý cùng một dữ liệu đầu vào. Vì vậy, nếu “số ngẫu nhiên” chỉ được tính từ dữ liệu công khai như hash của block trước và một nonce công khai, contract khác có thể tự tính lại chính xác kết quả đó.

~~~text
Ví nạp ETH vào RiggedRoll
          │
          ▼
RiggedRoll đọc nonce và tính trước kết quả
          │
     kết quả 0–5?
       ┌──┴──┐
      có     không
       │       └── revert NotWinningRoll
       ▼
RiggedRoll gửi 0.002 ETH gọi DiceGame.rollTheDice()
       │
       └── nếu thắng, DiceGame gửi tiền thưởng về RiggedRoll
~~~

## 2. Các file chính

- packages/hardhat/contracts/DiceGame.sol: contract trò chơi có sẵn. Challenge yêu cầu giữ nguyên file này.
- packages/hardhat/contracts/RiggedRoll.sol: contract dự đoán kết quả, gọi game khi thắng, nhận ETH và cho owner rút tiền.
- packages/hardhat/deploy/00_deploy_diceGame.ts: deploy DiceGame rồi gửi thêm 0.05 ETH để cấp vốn ban đầu cho game.
- packages/hardhat/deploy/01_deploy_riggedRoll.ts: deploy RiggedRoll, truyền địa chỉ DiceGame vào constructor.
- packages/hardhat/test/RiggedRoll.ts: các bài kiểm tra checkpoint.
- packages/nextjs/contracts/deployedContracts.ts: ABI và địa chỉ contract được sinh/cập nhật sau khi deploy.
- packages/nextjs/scaffold.config.ts: cấu hình chain frontend sử dụng. Hiện file đang để chains.hardhat; muốn frontend chạy với deployment Sepolia thì cần đổi sang chains.sepolia.

## 3. Đọc DiceGame.sol trước khi viết contract tấn công

### Cách tạo kết quả

DiceGame.rollTheDice() tính kết quả theo dạng:

~~~solidity
bytes32 prevHash = blockhash(block.number - 1);
bytes32 hash = keccak256(abi.encodePacked(prevHash, address(this), nonce));
uint256 roll = uint256(hash) % 16;
~~~

Ý nghĩa từng phần:

1. blockhash(block.number - 1) là hash của block ngay trước block đang chạy transaction. Khi transaction thực thi, hash đó đã công khai.
2. address(this) bên trong DiceGame chính là địa chỉ contract DiceGame.
3. nonce là biến public, bắt đầu từ 0 và tăng sau mỗi lần quay. RiggedRoll có thể đọc giá trị hiện tại trước khi gọi game.
4. abi.encodePacked(...) ghép ba giá trị theo đúng thứ tự; keccak256 tạo hash; % 16 đưa kết quả vào khoảng 0–15.
5. Chỉ 0–5 là thắng. 6–15 là thua.

Phí quay tối thiểu là 0.002 ETH. Trong mỗi lần quay, 40% phí được cộng vào prize; khi có người thắng, prize được trả và tính lại thành 10% số dư còn lại của DiceGame.

Lưu ý về source hiện tại: constructor tính prize bằng 10% số dư tại thời điểm contract được tạo, nhưng deploy script gửi 0.05 ETH bằng một giao dịch riêng sau đó. Vì vậy, khoản 0.05 ETH làm vốn cho game nhưng không tự làm prize thành 0.005 ETH ngay lúc deploy; hãy đọc biến prize trên contract để xem giá trị thực tế. Đây là khác biệt giữa việc nạp ETH sau deploy và truyền ETH vào constructor.

## 4. RiggedRoll.sol giải quyết challenge thế nào?

### Lưu địa chỉ game

Constructor nhận địa chỉ DiceGame và lưu vào biến diceGame. Khi deploy, script truyền địa chỉ DiceGame vừa deploy vào constructor này.

### Cho contract nhận ETH

~~~solidity
receive() external payable {}
~~~

Hàm này nhận ETH gửi trực tiếp, không kèm calldata. Nó cũng cho phép RiggedRoll nhận phần thưởng khi DiceGame gửi ETH về bằng call. Trước khi quay, RiggedRoll cần có ít nhất 0.002 ETH.

### Dự đoán rồi mới gọi game

~~~solidity
function riggedRoll() external {
    uint256 required = 0.002 ether;
    uint256 available = address(this).balance;
    if (available < required) revert NotEnoughETH(required, available);

    bytes32 prevHash = blockhash(block.number - 1);
    uint256 nonce = diceGame.nonce();
    bytes32 hash = keccak256(abi.encodePacked(prevHash, address(diceGame), nonce));
    uint256 roll = uint256(hash) % 16;

    if (roll > 5) revert NotWinningRoll(roll);
    diceGame.rollTheDice{value: required}();
}
~~~

Trình tự:

1. Đặt số tiền cần gửi là 0.002 ETH, kiểm tra số dư và revert NotEnoughETH(required, available) nếu thiếu.
2. Đọc block hash trước và nonce hiện tại của DiceGame.
3. Tạo hash cùng dữ liệu và cùng thứ tự như DiceGame. Trong address(diceGame), địa chỉ này phải là địa chỉ DiceGame; không thay bằng address(this) vì address(this) lúc này là RiggedRoll.
4. Lấy roll trong khoảng 0–15.
5. Nếu roll > 5, revert NotWinningRoll(roll) nên transaction không làm mất 0.002 ETH của contract. Người gửi vẫn có thể mất gas cho transaction bị revert.
6. Nếu kết quả từ 0–5, gọi rollTheDice và gửi chính xác 0.002 ETH. Khi game trả prize, receive() ở trên nhận ETH.

prevHash không đổi giữa lúc RiggedRoll dự đoán và lúc DiceGame được gọi trong cùng transaction. Nonce cũng chỉ tăng sau khi DiceGame tự tính kết quả, nên phép tính trước khớp với phép tính của game.

### Rút tiền thắng

Contract kế thừa Ownable; constructor Ownable(msg.sender) đặt ví deploy làm owner ban đầu. Hàm withdraw(address _addr, uint256 _amount):

- chỉ cho owner gọi nhờ onlyOwner;
- kiểm tra _amount không vượt số dư và revert InsufficientBalance(requested, available) nếu vượt;
- gửi ETH bằng call, sau đó kiểm tra việc gửi thành công.

Nếu muốn một ví khác làm owner, owner hiện tại cần gọi transferOwnership(addressMoi). Deploy script hiện tại không tự chuyển ownership.

## 5. Các bước chạy và kiểm tra ở local

Cài dependency một lần:

~~~powershell
yarn install
~~~

Mở ba terminal tại thư mục project:

**Terminal 1 — chạy blockchain local:**

~~~powershell
yarn chain
~~~

**Terminal 2 — deploy contract lên local chain:**

~~~powershell
yarn deploy
~~~

**Terminal 3 — chạy giao diện:**

~~~powershell
yarn start
~~~

Sau đó mở http://localhost:3000. Nếu muốn deploy lại lên một local chain sạch, dùng yarn deploy --reset khi chain local đang chạy.

Chạy các bài kiểm tra checkpoint bằng:

~~~powershell
yarn test
yarn test --grep "Checkpoint2"
yarn test --grep "Checkpoint3"
~~~

Checkpoint 2 kiểm tra dự đoán kết quả và gọi game; Checkpoint 3 kiểm tra quyền rút và lỗi khi rút quá số dư.

## 6. Deploy lên Sepolia

### Trước khi deploy

1. Tạo hoặc dùng deployer account đã được mã hóa cục bộ; nhập password khi Hardhat hỏi. Không commit .env hoặc private key.
2. Nạp Sepolia ETH vào deployer. Script 00_deploy_diceGame.ts gửi 0.05 ETH vào DiceGame sau khi deploy, vì vậy ví cần đủ tiền cho khoản đó cộng thêm gas.
3. Xác nhận Hardhat đang kết nối Sepolia và RPC hoạt động.

Deploy cả hai contract:

~~~powershell
yarn deploy --network sepolia
~~~

Thứ tự script là DiceGame trước, RiggedRoll sau. deployedContracts.ts được cập nhật để frontend biết ABI/địa chỉ mới.

Nếu DiceGame đã được deploy nhưng script lỗi khi nạp 0.05 ETH, lần chạy sau có thể tái sử dụng địa chỉ cũ nhưng vẫn cố gửi lại khoản funding 0.05 ETH. Nạp đủ Sepolia ETH rồi chạy lại; nếu chỉ muốn chạy script RiggedRoll sau khi DiceGame đã có deployment record, có thể dùng:

~~~powershell
yarn deploy --network sepolia --tags RiggedRoll
~~~

Không dùng --reset trên Sepolia trừ khi chủ ý tạo deployment mới và cập nhật lại tất cả địa chỉ.

### Nạp ETH cho RiggedRoll

Gửi ETH Sepolia tới địa chỉ RiggedRoll bằng wallet hoặc faucet. Số dư phải đạt tối thiểu 0.002 ETH để contract có thể gọi game. Đây là ETH testnet, không phải ETH Mainnet.

### Verify source trên Etherscan

~~~powershell
yarn verify --network sepolia
~~~

Thông báo already verified là bình thường nếu source đã được verify trước đó. Nếu gặp Max calls per sec rate limit reached, đợi một lúc rồi thử lại; shared Etherscan API key bị giới hạn tốc độ. Nếu gặp Unable to locate ContractCode, kiểm tra đúng network/địa chỉ và đợi explorer nhận deployment trước khi verify lại.

## 7. Deployment hiện tại và link đúng để nộp

Deployment được ghi trong project hiện tại:

| Contract | Địa chỉ Sepolia | Explorer |
|---|---|---|
| DiceGame | 0x2cccbeafc35ace52e3538677e7a6b2f9b4f7e713 | [Xem DiceGame trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0x2cccbeafc35ace52e3538677e7a6b2f9b4f7e713) |
| RiggedRoll | 0x786811ee1cf7999df2d10c0966af1c68b713f41f | [Xem RiggedRoll trên Sepolia Etherscan](https://sepolia.etherscan.io/address/0x786811ee1cf7999df2d10c0966af1c68b713f41f) |

RiggedRoll là contract thực hiện lời giải challenge, nên khi biểu mẫu yêu cầu contract/explorer link, dùng địa chỉ RiggedRoll. Link explorer phải có dạng /address/0x...; /tx/0x... dành cho transaction hash, không phải địa chỉ contract. Trước đó review báo đang kiểm tra source RiggedRoll.sol nhưng nhận DiceGame hoặc một địa chỉ không đúng. Sau khi deploy đúng RiggedRoll và verify, lệnh verify báo contract này đã được xác minh thành công.

Nếu biểu mẫu yêu cầu URL ứng dụng thay vì contract, cần nộp URL frontend Vercel của project. Địa chỉ Etherscan ở trên là link contract, không phải link frontend.

## 8. Các lỗi đã gặp và cách hiểu

| Lỗi/thông báo | Nguyên nhân hoặc cách xử lý |
|---|---|
| Undeclared identifier cho diceGame, NotEnoughETH hoặc NotWinningRoll trong DiceGame.sol | Logic của contract tấn công bị đặt nhầm vào DiceGame. Logic dự đoán thuộc RiggedRoll.sol; DiceGame được khôi phục và giữ nguyên. |
| insufficient funds ... want 50000000000000000 | Deployer không đủ tiền cho giao dịch gửi 0.05 ETH vào DiceGame cộng gas. Nạp thêm Sepolia ETH trước khi chạy deploy. |
| already verified: DiceGame nhưng challenge yêu cầu source RiggedRoll.sol | DiceGame và RiggedRoll là hai contract, hai địa chỉ khác nhau. Verify cả hai; gửi địa chỉ RiggedRoll khi cần chứng minh lời giải. |
| Max calls per sec rate limit reached (3/sec) | Giới hạn của shared Etherscan API key. Đợi rồi thử lại hoặc cấu hình API key riêng trong .env cục bộ. |
| Unable to locate ContractCode | Explorer chưa thấy bytecode tại địa chỉ/network được đưa vào, hoặc địa chỉ chưa phải deployment trên Sepolia. Kiểm tra transaction deploy, chain và địa chỉ; đợi explorer đồng bộ rồi verify lại. |
| Explorer báo địa chỉ không hợp lệ tại đường dẫn /tx/... | Dùng đường dẫn /address/ kèm contract address để mở contract; dùng /tx/ kèm transaction hash chỉ để mở transaction. |

## 9. Bảo mật và giới hạn của cách làm

Challenge cố ý dùng cách tạo số giả ngẫu nhiên yếu để minh họa lỗ hổng. Không dùng blockhash, timestamp, nonce công khai hay dữ liệu block trực tiếp làm random cho lottery, game có tiền thật hoặc NFT mint công khai. Ở ứng dụng thật, cân nhắc commit-reveal được thiết kế cẩn thận hoặc nguồn randomness có xác minh như Chainlink VRF; giải pháp nào cũng cần hiểu rõ giả định tin cậy và cách xử lý khi oracle không trả kết quả.
