// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {NFTAuctionMarket} from "../src/NFTAuctionMarket.sol";
import {NFTAuctionMarketV2} from "../src/NFTAuctionMarketV2.sol";

contract UpgradeAuctionMarketV2Script is Script {
    struct UpgradeResult {
        address proxy;
        address implementationV2;
    }

    function run() external returns (UpgradeResult memory result) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address proxyAddress = vm.envAddress("PROXY_ADDRESS");
        string memory marketMetadataUri = vm.envOr("MARKET_METADATA_URI", string("ipfs://market-v2"));

        vm.startBroadcast(deployerPrivateKey);

        NFTAuctionMarketV2 implementationV2 = new NFTAuctionMarketV2();
        NFTAuctionMarket(proxyAddress).upgradeToAndCall(
            address(implementationV2),
            abi.encodeCall(NFTAuctionMarketV2.initializeV2, (marketMetadataUri))
        );

        vm.stopBroadcast();

        result = UpgradeResult({proxy: proxyAddress, implementationV2: address(implementationV2)});
    }
}
