// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {NFTAuctionMarket} from "./NFTAuctionMarket.sol";

/// @title NFTAuctionMarketV2
/// @notice Simple upgrade target used to verify UUPS upgrades.
contract NFTAuctionMarketV2 is NFTAuctionMarket {
    string public marketMetadataURI;

    function initializeV2(string calldata marketMetadataUri_) external reinitializer(2) onlyOwner {
        marketMetadataURI = marketMetadataUri_;
    }

    function setMarketMetadataURI(string calldata marketMetadataUri_) external onlyOwner {
        marketMetadataURI = marketMetadataUri_;
    }

    function version() external pure returns (string memory) {
        return "V2";
    }
}
