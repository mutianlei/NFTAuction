// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {AuctionNFT} from "../src/AuctionNFT.sol";
import {NFTAuctionMarket} from "../src/NFTAuctionMarket.sol";
import {NFTAuctionMarketV2} from "../src/NFTAuctionMarketV2.sol";
import {NFTAuctionMarketV3} from "../src/NFTAuctionMarketV3.sol";

contract MockERC20 is ERC20 {
    uint8 private immutable TOKEN_DECIMALS;

    constructor(string memory name_, string memory symbol_, uint8 decimals_) ERC20(name_, symbol_) {
        TOKEN_DECIMALS = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return TOKEN_DECIMALS;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MockAggregatorV3 {
    uint8 public immutable DECIMALS;
    int256 private latestAnswer;
    uint80 private latestRoundId;
    uint256 private latestUpdatedAt;

    constructor(uint8 decimals_, int256 answer_) {
        DECIMALS = decimals_;
        setAnswer(answer_);
    }

    function decimals() external view returns (uint8) {
        return DECIMALS;
    }

    function setAnswer(int256 answer_) public {
        latestAnswer = answer_;
        latestRoundId += 1;
        latestUpdatedAt = block.timestamp;
    }

    function description() external pure returns (string memory) {
        return "mock";
    }

    function version() external pure returns (uint256) {
        return 1;
    }

    function getRoundData(
        uint80 roundId
    ) external view returns (uint80, int256, uint256, uint256, uint80) {
        return (roundId, latestAnswer, latestUpdatedAt, latestUpdatedAt, roundId);
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (latestRoundId, latestAnswer, latestUpdatedAt, latestUpdatedAt, latestRoundId);
    }
}

contract NFTAuctionMarketTest is Test {
    uint256 internal constant ONE_ETH = 1 ether;
    uint256 internal constant INITIAL_ERC20_BALANCE = 100_000e6;

    address internal seller = makeAddr("seller");
    address internal bidder1 = makeAddr("bidder1");
    address internal bidder2 = makeAddr("bidder2");

    AuctionNFT internal nft;
    MockERC20 internal bidToken;
    MockAggregatorV3 internal ethUsdFeed;
    MockAggregatorV3 internal erc20UsdFeed;
    NFTAuctionMarket internal implementation;
    NFTAuctionMarket internal market;

    function setUp() public {
        nft = new AuctionNFT("Auction NFT", "ANFT");
        bidToken = new MockERC20("Mock USD", "mUSD", 6);
        ethUsdFeed = new MockAggregatorV3(8, 3_000e8);
        erc20UsdFeed = new MockAggregatorV3(8, 2e8);

        implementation = new NFTAuctionMarket();
        ERC1967Proxy proxy = new ERC1967Proxy(
            address(implementation), abi.encodeCall(NFTAuctionMarket.initialize, (address(this)))
        );
        market = NFTAuctionMarket(address(proxy));

        market.setPriceFeed(address(0), address(ethUsdFeed), 18);
        market.setPriceFeed(address(bidToken), address(erc20UsdFeed), 6);

        vm.deal(seller, 100 ether);
        vm.deal(bidder1, 100 ether);
        vm.deal(bidder2, 100 ether);

        bidToken.mint(bidder1, INITIAL_ERC20_BALANCE);
        bidToken.mint(bidder2, INITIAL_ERC20_BALANCE);
    }

    function testInitializeSetsOwnerAndState() public view {
        assertEq(market.owner(), address(this));
        assertEq(market.nextAuctionId(), 1);
    }

    function testCreateAuctionAndBidWithEthThenSettle() public {
        uint256 tokenId = _mintNftToSeller();
        uint256 auctionId = _createAuction(tokenId, address(0), ONE_ETH, 0, 3 days);

        uint256 bidder1StartingBalance = bidder1.balance;

        vm.prank(bidder1);
        market.bidWithEth{value: ONE_ETH}(auctionId);

        (,,,,,,, bool settledAfterFirstBid, address highestBidderAfterFirstBid, uint256 highestBidAfterFirstBid) =
            market.auctions(auctionId);
        assertFalse(settledAfterFirstBid);
        assertEq(highestBidderAfterFirstBid, bidder1);
        assertEq(highestBidAfterFirstBid, ONE_ETH);

        vm.prank(bidder2);
        market.bidWithEth{value: 2 ether}(auctionId);

        assertEq(bidder1.balance, bidder1StartingBalance);

        vm.warp(block.timestamp + 3 days + 1);

        uint256 sellerBalanceBeforeSettlement = seller.balance;
        market.settleAuction(auctionId);

        assertEq(nft.ownerOf(tokenId), bidder2);
        assertEq(seller.balance, sellerBalanceBeforeSettlement + 2 ether);

        (,,,,,,, bool settled, address highestBidder, uint256 highestBid) = market.auctions(auctionId);
        assertTrue(settled);
        assertEq(highestBidder, bidder2);
        assertEq(highestBid, 2 ether);
    }

    function testBidWithErc20RefundsPreviousBidderAndSettles() public {
        uint256 tokenId = _mintNftToSeller();
        uint256 auctionId = _createAuction(tokenId, address(bidToken), 500e6, 0, 2 days);

        vm.startPrank(bidder1);
        bidToken.approve(address(market), type(uint256).max);
        market.bidWithErc20(auctionId, 600e6);
        vm.stopPrank();

        assertEq(bidToken.balanceOf(address(market)), 600e6);
        assertEq(bidToken.balanceOf(bidder1), INITIAL_ERC20_BALANCE - 600e6);

        vm.startPrank(bidder2);
        bidToken.approve(address(market), type(uint256).max);
        market.bidWithErc20(auctionId, 800e6);
        vm.stopPrank();

        assertEq(bidToken.balanceOf(address(market)), 800e6);
        assertEq(bidToken.balanceOf(bidder1), INITIAL_ERC20_BALANCE);

        vm.warp(block.timestamp + 2 days + 1);

        uint256 sellerTokenBalanceBeforeSettlement = bidToken.balanceOf(seller);
        market.settleAuction(auctionId);

        assertEq(nft.ownerOf(tokenId), bidder2);
        assertEq(bidToken.balanceOf(seller), sellerTokenBalanceBeforeSettlement + 800e6);
        assertEq(bidToken.balanceOf(address(market)), 0);
    }

    function testSettleAuctionWithoutBidsReturnsNftToSeller() public {
        uint256 tokenId = _mintNftToSeller();
        uint256 auctionId = _createAuction(tokenId, address(0), ONE_ETH, 0, 1 days);

        vm.warp(block.timestamp + 1 days + 1);
        market.settleAuction(auctionId);

        assertEq(nft.ownerOf(tokenId), seller);
        (,,,,,,, bool settled,, uint256 highestBid) = market.auctions(auctionId);
        assertTrue(settled);
        assertEq(highestBid, 0);
    }

    function testPriceFeedQuotesForEthAndErc20() public view {
        uint256 ethUsdValue = market.quoteTokenToUsd(address(0), 2 ether);
        uint256 erc20UsdValue = market.quoteTokenToUsd(address(bidToken), 15e6);

        assertEq(market.getUsdPrice(address(0)), 3_000e18);
        assertEq(ethUsdValue, 6_000e18);
        assertEq(market.getUsdPrice(address(bidToken)), 2e18);
        assertEq(erc20UsdValue, 30e18);
    }

    function testGetHighestBidUsdValueUsesAuctionPaymentTokenFeed() public {
        uint256 tokenId = _mintNftToSeller();
        uint256 auctionId = _createAuction(tokenId, address(bidToken), 500e6, 0, 1 days);

        vm.startPrank(bidder1);
        bidToken.approve(address(market), type(uint256).max);
        market.bidWithErc20(auctionId, 700e6);
        vm.stopPrank();

        assertEq(market.getHighestBidUsdValue(auctionId), 1_400e18);
    }

    function testUUPSUpgradePreservesStateAndAddsV2Functionality() public {
        uint256 tokenId = _mintNftToSeller();
        uint256 auctionId = _createAuction(tokenId, address(0), ONE_ETH, 0, 1 days);

        NFTAuctionMarketV2 newImplementation = new NFTAuctionMarketV2();
        market.upgradeToAndCall(
            address(newImplementation), abi.encodeCall(NFTAuctionMarketV2.initializeV2, ("ipfs://market-v2"))
        );

        NFTAuctionMarketV2 upgradedMarket = NFTAuctionMarketV2(address(market));

        assertEq(upgradedMarket.owner(), address(this));
        assertEq(upgradedMarket.version(), "V2");
        assertEq(upgradedMarket.marketMetadataURI(), "ipfs://market-v2");
        assertEq(upgradedMarket.nextAuctionId(), 2);

        (address auctionSeller,,,,,,,,,) = upgradedMarket.auctions(auctionId);
        assertEq(auctionSeller, seller);

        upgradedMarket.setMarketMetadataURI("ipfs://market-v2-updated");
        assertEq(upgradedMarket.marketMetadataURI(), "ipfs://market-v2-updated");
    }

    function testUUPSUpgradeToV3PreservesStateAndUsesV3Logic() public {
        uint256 tokenId = _mintNftToSeller();
        uint256 auctionId = _createAuction(tokenId, address(bidToken), 500e6, 0, 1 days);

        NFTAuctionMarketV2 implementationV2 = new NFTAuctionMarketV2();
        market.upgradeToAndCall(
            address(implementationV2), abi.encodeCall(NFTAuctionMarketV2.initializeV2, ("ipfs://market-v2"))
        );

        NFTAuctionMarketV3 implementationV3 = new NFTAuctionMarketV3();
        NFTAuctionMarket(address(market)).upgradeToAndCall(address(implementationV3), bytes(""));

        NFTAuctionMarketV3 upgradedMarket = NFTAuctionMarketV3(address(market));

        assertEq(upgradedMarket.owner(), address(this));
        assertEq(upgradedMarket.version(), "V3");
        assertEq(upgradedMarket.marketMetadataURI(), "ipfs://market-v2");
        assertEq(upgradedMarket.nextAuctionId(), 2);

        (address auctionSeller,,,,,,,,,) = upgradedMarket.auctions(auctionId);
        assertEq(auctionSeller, seller);

        upgradedMarket.setMarketMetadataURI("ipfs://market-v3-updated");
        assertEq(upgradedMarket.marketMetadataURI(), "ipfs://market-v3-updated");
    }

    function _mintNftToSeller() internal returns (uint256 tokenId) {
        vm.prank(seller);
        tokenId = nft.mint("ipfs://token");
    }

    function _createAuction(
        uint256 tokenId,
        address paymentToken,
        uint256 minBid,
        uint64 startOffset,
        uint64 duration
    ) internal returns (uint256 auctionId) {
        uint64 startTime = uint64(block.timestamp + startOffset);
        uint64 endTime = startTime + duration;

        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        auctionId = market.createAuction(address(nft), tokenId, paymentToken, minBid, startTime, endTime);
        vm.stopPrank();
    }
}
