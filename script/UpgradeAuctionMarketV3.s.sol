// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {NFTAuctionMarket} from "../src/NFTAuctionMarket.sol";
import {NFTAuctionMarketV3} from "../src/NFTAuctionMarketV3.sol";

contract UpgradeAuctionMarketV3Script is Script {
    struct UpgradeResult {
        address proxy;
        address implementationV3;
    }

    function run() external returns (UpgradeResult memory result) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address proxyAddress = vm.envAddress("PROXY_ADDRESS");
        string memory marketMetadataUri = vm.envOr("MARKET_METADATA_URI", string("ipfs://market-v3"));

        vm.startBroadcast(deployerPrivateKey);

        NFTAuctionMarketV3 implementationV3 = new NFTAuctionMarketV3();
        NFTAuctionMarket(proxyAddress).upgradeToAndCall(
            address(implementationV3), abi.encodeCall(NFTAuctionMarketV3.initializeV3, (marketMetadataUri))
        );

        vm.stopBroadcast();

        result = UpgradeResult({proxy: proxyAddress, implementationV3: address(implementationV3)});
    }
}
