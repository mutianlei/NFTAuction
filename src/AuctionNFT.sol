// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721URIStorage} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";

/// @title AuctionNFT
/// @notice Minimal ERC721 used by the auction market project.
contract AuctionNFT is ERC721URIStorage {
    uint256 public nextTokenId = 1;

    constructor(string memory name_, string memory symbol_) ERC721(name_, symbol_) {}

    /// @notice Mint an NFT to the caller.
    function mint(string calldata tokenUri_) external returns (uint256 tokenId) {
        tokenId = _mintTo(msg.sender, tokenUri_);
    }

    /// @notice Mint an NFT to a target account.
    function mintTo(address to, string calldata tokenUri_) external returns (uint256 tokenId) {
        tokenId = _mintTo(to, tokenUri_);
    }

    function _mintTo(address to, string calldata tokenUri_) internal returns (uint256 tokenId) {
        require(to != address(0), "invalid recipient");

        tokenId = nextTokenId;
        unchecked {
            nextTokenId = tokenId + 1;
        }

        _safeMint(to, tokenId);
        _setTokenURI(tokenId, tokenUri_);
    }
}
