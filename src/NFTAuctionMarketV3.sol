// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ERC721Holder} from "@openzeppelin/contracts/token/ERC721/utils/ERC721Holder.sol";
import {AggregatorV3Interface} from "chainlink-brownie-contracts/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/// @title NFTAuctionMarketV3
/// @notice Market implementation upgraded to OpenZeppelin ReentrancyGuard.
contract NFTAuctionMarketV3 is Initializable, ERC721Holder, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    address public constant NATIVE_TOKEN = address(0);
    uint256 public constant USD_PRECISION = 1e18;

    struct Auction {
        address seller;
        address nft;
        uint256 tokenId;
        address paymentToken;
        uint256 minBid;
        uint64 startTime;
        uint64 endTime;
        bool settled;
        address highestBidder;
        uint256 highestBid;
    }

    struct PriceFeedConfig {
        address feed;
        uint8 tokenDecimals;
    }

    uint256 private legacyReentrancyStatus;
    uint256 public nextAuctionId;
    mapping(uint256 auctionId => Auction auction) public auctions;
    mapping(address paymentToken => PriceFeedConfig config) public priceFeedConfigs;
    string public marketMetadataURI;

    event AuctionCreated(
        uint256 indexed auctionId,
        address indexed seller,
        address indexed nft,
        uint256 tokenId,
        address paymentToken,
        uint256 minBid,
        uint64 startTime,
        uint64 endTime
    );
    event BidPlaced(uint256 indexed auctionId, address indexed bidder, address paymentToken, uint256 amount);
    event AuctionSettled(uint256 indexed auctionId, address indexed winner, uint256 amount);
    event PriceFeedConfigured(address indexed paymentToken, address indexed feed, uint8 tokenDecimals);

    error InvalidAuction();
    error InvalidAuctionWindow();
    error InvalidPaymentToken();
    error InvalidBid();
    error MissingPriceFeed();
    error InvalidPriceFeed();
    error AuctionNotStarted();
    error AuctionEnded();
    error AuctionStillActive();
    error AuctionAlreadySettled();
    error SellerCannotBid();
    error NotTokenOwner();
    error TransferFailed();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address initialOwner) external initializer {
        __Ownable_init(initialOwner);
        nextAuctionId = 1;
    }

    function initializeV3(string calldata marketMetadataUri_) external reinitializer(3) onlyOwner {
        marketMetadataURI = marketMetadataUri_;
    }

    function createAuction(
        address nft,
        uint256 tokenId,
        address paymentToken,
        uint256 minBid,
        uint64 startTime,
        uint64 endTime
    ) external nonReentrant returns (uint256 auctionId) {
        if (nft == address(0)) revert InvalidAuction();
        if (minBid == 0) revert InvalidBid();
        if (endTime <= startTime || endTime <= block.timestamp) revert InvalidAuctionWindow();
        if (paymentToken != NATIVE_TOKEN && paymentToken.code.length == 0) revert InvalidPaymentToken();
        if (IERC721(nft).ownerOf(tokenId) != msg.sender) revert NotTokenOwner();

        auctionId = nextAuctionId;
        unchecked {
            nextAuctionId = auctionId + 1;
        }

        auctions[auctionId] = Auction({
            seller: msg.sender,
            nft: nft,
            tokenId: tokenId,
            paymentToken: paymentToken,
            minBid: minBid,
            startTime: startTime,
            endTime: endTime,
            settled: false,
            highestBidder: address(0),
            highestBid: 0
        });

        IERC721(nft).safeTransferFrom(msg.sender, address(this), tokenId);

        emit AuctionCreated(auctionId, msg.sender, nft, tokenId, paymentToken, minBid, startTime, endTime);
    }

    function setPriceFeed(address paymentToken, address feed, uint8 tokenDecimals) external onlyOwner {
        if (feed.code.length == 0) revert InvalidPriceFeed();
        if (paymentToken != NATIVE_TOKEN && paymentToken.code.length == 0) revert InvalidPaymentToken();
        if (tokenDecimals == 0) revert InvalidPriceFeed();

        priceFeedConfigs[paymentToken] = PriceFeedConfig({feed: feed, tokenDecimals: tokenDecimals});

        emit PriceFeedConfigured(paymentToken, feed, tokenDecimals);
    }

    function bidWithEth(uint256 auctionId) external payable nonReentrant {
        Auction storage auction = auctions[auctionId];

        if (auction.seller == address(0)) revert InvalidAuction();
        if (auction.paymentToken != NATIVE_TOKEN) revert InvalidPaymentToken();

        _placeBid(auctionId, auction, msg.sender, msg.value);
    }

    function bidWithErc20(uint256 auctionId, uint256 amount) external nonReentrant {
        Auction storage auction = auctions[auctionId];

        if (auction.seller == address(0)) revert InvalidAuction();
        if (auction.paymentToken == NATIVE_TOKEN) revert InvalidPaymentToken();
        if (amount == 0) revert InvalidBid();

        IERC20 token = IERC20(auction.paymentToken);
        token.safeTransferFrom(msg.sender, address(this), amount);

        _placeBid(auctionId, auction, msg.sender, amount);
    }

    function settleAuction(uint256 auctionId) external nonReentrant {
        Auction storage auction = auctions[auctionId];

        if (auction.seller == address(0)) revert InvalidAuction();
        if (auction.settled) revert AuctionAlreadySettled();
        if (block.timestamp < auction.endTime) revert AuctionStillActive();

        auction.settled = true;

        if (auction.highestBidder == address(0)) {
            IERC721(auction.nft).safeTransferFrom(address(this), auction.seller, auction.tokenId);
            emit AuctionSettled(auctionId, address(0), 0);
            return;
        }

        IERC721(auction.nft).safeTransferFrom(address(this), auction.highestBidder, auction.tokenId);
        _payout(auction.paymentToken, auction.seller, auction.highestBid);

        emit AuctionSettled(auctionId, auction.highestBidder, auction.highestBid);
    }

    function isAuctionActive(uint256 auctionId) external view returns (bool) {
        Auction storage auction = auctions[auctionId];
        return
            auction.seller != address(0) &&
            !auction.settled &&
            block.timestamp >= auction.startTime &&
            block.timestamp < auction.endTime;
    }

    function getUsdPrice(address paymentToken) public view returns (uint256 priceUsd18) {
        PriceFeedConfig memory config = priceFeedConfigs[paymentToken];
        if (config.feed == address(0)) revert MissingPriceFeed();

        AggregatorV3Interface feed = AggregatorV3Interface(config.feed);
        (, int256 answer, , uint256 updatedAt, ) = feed.latestRoundData();
        if (answer <= 0 || updatedAt == 0) revert InvalidPriceFeed();

        uint256 feedPrecision = 10 ** uint256(feed.decimals());
        // forge-lint: disable-next-line(unsafe-typecast)
        priceUsd18 = Math.mulDiv(uint256(answer), USD_PRECISION, feedPrecision);
    }

    function quoteTokenToUsd(address paymentToken, uint256 amount) public view returns (uint256 usdValue18) {
        PriceFeedConfig memory config = priceFeedConfigs[paymentToken];
        if (config.feed == address(0)) revert MissingPriceFeed();

        uint256 tokenPrecision = 10 ** uint256(config.tokenDecimals);
        usdValue18 = Math.mulDiv(amount, getUsdPrice(paymentToken), tokenPrecision);
    }

    function getAuctionBidUsdValue(uint256 auctionId, uint256 amount) external view returns (uint256 usdValue18) {
        Auction storage auction = auctions[auctionId];
        if (auction.seller == address(0)) revert InvalidAuction();

        usdValue18 = quoteTokenToUsd(auction.paymentToken, amount);
    }

    function getHighestBidUsdValue(uint256 auctionId) external view returns (uint256 usdValue18) {
        Auction storage auction = auctions[auctionId];
        if (auction.seller == address(0)) revert InvalidAuction();

        usdValue18 = quoteTokenToUsd(auction.paymentToken, auction.highestBid);
    }

    function setMarketMetadataURI(string calldata marketMetadataUri_) external onlyOwner {
        marketMetadataURI = marketMetadataUri_;
    }

    function version() external pure returns (string memory) {
        return "V3";
    }

    function _placeBid(uint256 auctionId, Auction storage auction, address bidder, uint256 amount) internal {
        if (auction.settled) revert AuctionAlreadySettled();
        if (bidder == auction.seller) revert SellerCannotBid();
        if (block.timestamp < auction.startTime) revert AuctionNotStarted();
        if (block.timestamp >= auction.endTime) revert AuctionEnded();
        if (amount < auction.minBid || amount <= auction.highestBid) revert InvalidBid();

        address previousBidder = auction.highestBidder;
        uint256 previousBid = auction.highestBid;

        auction.highestBidder = bidder;
        auction.highestBid = amount;

        if (previousBidder != address(0)) {
            _payout(auction.paymentToken, previousBidder, previousBid);
        }

        emit BidPlaced(auctionId, bidder, auction.paymentToken, amount);
    }

    function _payout(address paymentToken, address to, uint256 amount) internal {
        if (amount == 0) {
            return;
        }

        if (paymentToken == NATIVE_TOKEN) {
            (bool success, ) = payable(to).call{value: amount}("");
            if (!success) revert TransferFailed();
            return;
        }

        IERC20(paymentToken).safeTransfer(to, amount);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}
}
