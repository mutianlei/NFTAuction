// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {AuctionNFT} from "../src/AuctionNFT.sol";
import {NFTAuctionMarket} from "../src/NFTAuctionMarket.sol";

contract DeployAuctionMarketScript is Script {
    struct DeploymentResult {
        address nft;
        address implementation;
        address proxy;
        address owner;
    }

    function run() external returns (DeploymentResult memory result) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        address finalOwner = vm.envOr("OWNER_ADDRESS", deployer);

        string memory nftName = vm.envOr("NFT_NAME", string("Auction NFT"));
        string memory nftSymbol = vm.envOr("NFT_SYMBOL", string("ANFT"));

        address ethUsdFeed = vm.envAddress("ETH_USD_FEED");
        uint256 nativeTokenDecimals = vm.envOr("NATIVE_TOKEN_DECIMALS", uint256(18));

        address erc20Token = vm.envOr("ERC20_TOKEN", address(0));
        address erc20UsdFeed = vm.envOr("ERC20_USD_FEED", address(0));
        uint256 erc20Decimals = vm.envOr("ERC20_DECIMALS", uint256(18));

        require(nativeTokenDecimals <= type(uint8).max, "native decimals too large");
        require(erc20Decimals <= type(uint8).max, "erc20 decimals too large");

        vm.startBroadcast(deployerPrivateKey);

        AuctionNFT nft = new AuctionNFT(nftName, nftSymbol);
        NFTAuctionMarket implementation = new NFTAuctionMarket();

        ERC1967Proxy proxy =
            new ERC1967Proxy(address(implementation), abi.encodeCall(NFTAuctionMarket.initialize, (deployer)));
        NFTAuctionMarket market = NFTAuctionMarket(address(proxy));

        // forge-lint: disable-next-line(unsafe-typecast)
        market.setPriceFeed(address(0), ethUsdFeed, uint8(nativeTokenDecimals));

        if (erc20Token != address(0) && erc20UsdFeed != address(0)) {
            // forge-lint: disable-next-line(unsafe-typecast)
            market.setPriceFeed(erc20Token, erc20UsdFeed, uint8(erc20Decimals));
        }

        if (finalOwner != deployer) {
            market.transferOwnership(finalOwner);
        }

        vm.stopBroadcast();

        result = DeploymentResult({
            nft: address(nft),
            implementation: address(implementation),
            proxy: address(proxy),
            owner: finalOwner
        });
    }
}
