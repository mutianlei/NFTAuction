# NFT Auction Market

一个基于 Foundry 的 NFT 拍卖市场示例项目，包含 ERC721 NFT、ETH / ERC20 出价、Chainlink 美元报价、UUPS 可升级代理，以及从 V1 升级到 V2 / V3 的完整测试与脚本。

当前仓库只提交项目源码与配置，不提交 `lib/` 依赖目录。拉取项目后请自行执行 `forge install` 安装依赖。

## Features

- ERC721 NFT 铸造与转移
- 英式拍卖，支持 ETH 或单一 ERC20 出价
- 自动退还上一位最高出价者
- Chainlink price feed，将 ETH / ERC20 金额换算为 USD
- UUPS 升级代理
- V1 -> V2 -> V3 升级测试
- Foundry 部署、升级、验证脚本

## Contracts

### Core contracts

- [`src/AuctionNFT.sol`](/mnt/d/project/hardhat3/nft/src/AuctionNFT.sol)
  一个最小化的 ERC721 NFT 合约，基于 `ERC721URIStorage`，支持 `mint` 和 `mintTo`。

- [`src/NFTAuctionMarket.sol`](/mnt/d/project/hardhat3/nft/src/NFTAuctionMarket.sol)
  市场 V1 实现合约。
  使用 UUPSUpgradeable，保留手写版防重入逻辑，支持：
  - 创建拍卖
  - ETH 出价
  - ERC20 出价
  - 结算拍卖
  - Chainlink USD 报价

- [`src/NFTAuctionMarketV2.sol`](/mnt/d/project/hardhat3/nft/src/NFTAuctionMarketV2.sol)
  V2 升级版本。
  在保持原有存储布局兼容的前提下，新增 `marketMetadataURI`、`initializeV2(...)`、`setMarketMetadataURI(...)` 和 `version()`.

- [`src/NFTAuctionMarketV3.sol`](/mnt/d/project/hardhat3/nft/src/NFTAuctionMarketV3.sol)
  V3 升级版本。
  目标是演示升级到 OpenZeppelin `ReentrancyGuard` 的路线，同时保留 UUPS 升级能力与已有状态。

### Scripts

- [`script/DeployAuctionMarket.s.sol`](/mnt/d/project/hardhat3/nft/script/DeployAuctionMarket.s.sol)
  部署 NFT、V1 实现合约、ERC1967 代理，并配置 price feed。

- [`script/UpgradeAuctionMarketV2.s.sol`](/mnt/d/project/hardhat3/nft/script/UpgradeAuctionMarketV2.s.sol)
  将代理升级到 V2，并调用 `initializeV2(...)`。

- [`script/UpgradeAuctionMarketV3.s.sol`](/mnt/d/project/hardhat3/nft/script/UpgradeAuctionMarketV3.s.sol)
  将代理升级到 V3，并调用 `initializeV3(...)`。

### Tests

- [`test/NFTAuctionMarket.t.sol`](/mnt/d/project/hardhat3/nft/test/NFTAuctionMarket.t.sol)
  覆盖：
  - 初始化
  - ETH 拍卖流程
  - ERC20 拍卖流程
  - 无人出价时退回 NFT
  - Chainlink 价格换算
  - UUPS 升级到 V2
  - UUPS 升级到 V3

## Project structure

```text
nft/
├─ src/
│  ├─ AuctionNFT.sol
│  ├─ Counter.sol
│  ├─ NFTAuctionMarket.sol
│  ├─ NFTAuctionMarketV2.sol
│  └─ NFTAuctionMarketV3.sol
├─ script/
│  ├─ DeployAuctionMarket.s.sol
│  ├─ UpgradeAuctionMarketV2.s.sol
│  └─ UpgradeAuctionMarketV3.s.sol
├─ test/
│  └─ NFTAuctionMarket.t.sol
├─ foundry.toml
├─ foundry.lock
├─ remappings.txt
└─ .env.example
```

## Architecture

### NFT contract

`AuctionNFT` 基于 OpenZeppelin `ERC721URIStorage` 实现，支持：

- `mint(string tokenUri)`：铸造给调用者
- `mintTo(address to, string tokenUri)`：铸造给指定地址
- 标准 ERC721 授权与安全转移

### Auction market

每个拍卖只接受一种支付资产：

- `paymentToken == address(0)` 表示 ETH
- `paymentToken != address(0)` 表示某个 ERC20

核心函数：

- `createAuction(...)`
- `bidWithEth(...)`
- `bidWithErc20(...)`
- `settleAuction(...)`
- `setPriceFeed(...)`
- `quoteTokenToUsd(...)`

设计上包含这些约束：

- 卖家不能给自己的拍卖出价
- 后来的有效最高出价会自动退款给上一位最高出价者
- 拍卖结束后才能结算
- 无人出价时 NFT 会退回卖家

### Upgrade path

- `V1`: [`NFTAuctionMarket.sol`](/mnt/d/project/hardhat3/nft/src/NFTAuctionMarket.sol)
  - 手写 `nonReentrant` 防重入
  - 初始可升级市场逻辑

- `V2`: [`NFTAuctionMarketV2.sol`](/mnt/d/project/hardhat3/nft/src/NFTAuctionMarketV2.sol)
  - 新增 `marketMetadataURI`
  - 使用 `initializeV2(...)` 完成升级初始化
  - `version()` 返回 `"V2"`

- `V3`: [`NFTAuctionMarketV3.sol`](/mnt/d/project/hardhat3/nft/src/NFTAuctionMarketV3.sol)
  - 使用 OpenZeppelin `ReentrancyGuard`
  - 保留 `marketMetadataURI`
  - 使用 `initializeV3(...)` 完成升级初始化
  - `version()` 返回 `"V3"`

## Dependencies

本仓库不提交 `lib/`，请在首次 clone 后安装依赖：

```bash
forge install foundry-rs/forge-std
forge install OpenZeppelin/openzeppelin-contracts
forge install OpenZeppelin/openzeppelin-contracts-upgradeable
forge install smartcontractkit/chainlink
forge install smartcontractkit/chainlink-brownie-contracts
```

安装完成后可以检查 remappings：

```bash
cat remappings.txt
```

## Setup

确保本机已经安装 Foundry：

```bash
forge --version
```

复制环境变量模板：

```bash
cp .env.example .env
```

然后按你的账户和网络配置填写 `.env`。

## Environment variables

参考 [`.env.example`](/mnt/d/project/hardhat3/nft/.env.example)：

- `PRIVATE_KEY`
  部署 / 升级账户私钥

- `SEPOLIA_RPC_URL`
  Sepolia RPC 地址

- `OWNER_ADDRESS`
  最终 owner 地址；留空时默认使用部署账户

- `NFT_NAME`
  NFT 名称

- `NFT_SYMBOL`
  NFT 符号

- `ETH_USD_FEED`
  ETH/USD Chainlink feed 地址

- `NATIVE_TOKEN_DECIMALS`
  原生 ETH 精度，默认 `18`

- `ERC20_TOKEN`
  可选 ERC20 地址；如果不使用 ERC20 出价，可以保持零地址

- `ERC20_USD_FEED`
  可选 ERC20/USD Chainlink feed 地址

- `ERC20_DECIMALS`
  可选 ERC20 精度

- `ETHERSCAN_API_KEY`
  Etherscan 合约验证使用

- `PROXY_ADDRESS`
  升级脚本读取的代理地址

- `MARKET_METADATA_URI`
  V2 / V3 升级时使用的市场元数据 URI

## Build and test

编译：

```bash
forge build
```

运行全部测试：

```bash
forge test
```

查看详细日志：

```bash
forge test -vvv
```

只运行某一个测试函数：

```bash
forge test --match-test testBidWithErc20RefundsPreviousBidderAndSettles -vvv
```

## Deployment

### Deploy V1

```bash
forge script script/DeployAuctionMarket.s.sol:DeployAuctionMarketScript \
  --rpc-url $SEPOLIA_RPC_URL \
  --broadcast
```

部署脚本会：

1. 部署 `AuctionNFT`
2. 部署 `NFTAuctionMarket` V1 实现合约
3. 部署 `ERC1967Proxy`
4. 通过代理执行 `initialize(...)`
5. 配置 ETH 对 USD 的 Chainlink feed
6. 如果提供 ERC20 配置，则同时配置 ERC20 feed
7. 如果 `OWNER_ADDRESS` 与部署者不同，则转移 owner

### Upgrade to V2

```bash
forge script script/UpgradeAuctionMarketV2.s.sol:UpgradeAuctionMarketV2Script \
  --rpc-url $SEPOLIA_RPC_URL \
  --broadcast
```

升级脚本会：

1. 部署 `NFTAuctionMarketV2`
2. 调用代理的 `upgradeToAndCall(...)`
3. 执行 `initializeV2(...)`

### Upgrade to V3

```bash
forge script script/UpgradeAuctionMarketV3.s.sol:UpgradeAuctionMarketV3Script \
  --rpc-url $SEPOLIA_RPC_URL \
  --broadcast
```

升级脚本会：

1. 部署 `NFTAuctionMarketV3`
2. 调用代理的 `upgradeToAndCall(...)`
3. 执行 `initializeV3(...)`

## Verify contracts on Etherscan

如果你已经配置好 `ETHERSCAN_API_KEY`，可以直接验证：

```bash
forge verify-contract <CONTRACT_ADDRESS> <PATH:CONTRACT_NAME> \
  --chain sepolia \
  --etherscan-api-key $ETHERSCAN_API_KEY \
  --watch
```

例如验证 V3 实现合约：

```bash
forge verify-contract 0xe67C0fa7Ba063E3474beB23E04100935Be7f7D03 \
  src/NFTAuctionMarketV3.sol:NFTAuctionMarketV3 \
  --chain sepolia \
  --etherscan-api-key $ETHERSCAN_API_KEY \
  --watch
```

## Sepolia deployment record

当前已完成一套 Sepolia 演示部署与升级：

- NFT: `0xdc2942d18184859fc272D4244283E0D560C6030B`
- Market proxy: `0x4A710caE32E089e76e495E87Ee4E435A56C7772F`
- V1 implementation: `0xa503a9780CCb9b3734221cE0bDA7E8d69aCA185f`
- V3 implementation: `0xe67C0fa7Ba063E3474beB23E04100935Be7f7D03`

Etherscan:

- Proxy:
  `https://sepolia.etherscan.io/address/0x4A710caE32E089e76e495E87Ee4E435A56C7772F`
- V3 implementation:
  `https://sepolia.etherscan.io/address/0xe67C0fa7Ba063E3474beB23E04100935Be7f7D03`
- NFT:
  `https://sepolia.etherscan.io/address/0xdc2942d18184859fc272D4244283E0D560C6030B`

## Notes

- 代理地址页面显示的是 `ERC1967Proxy` 源码，这是正常现象；真正的业务逻辑在 implementation 地址上。
- 与代理交互时，日常读写应以代理地址为入口，而不是直接使用实现合约地址。
- `initialize(...)`、`initializeV2(...)`、`initializeV3(...)` 出现在 ABI 中是正常的，但是否还能调用成功取决于 `initializer` / `reinitializer` 状态。
- 如果你计划公开仓库，请不要提交 `.env`。

## License

MIT
