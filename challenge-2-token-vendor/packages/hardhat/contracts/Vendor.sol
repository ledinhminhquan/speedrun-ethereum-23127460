pragma solidity 0.8.20; //Do not change the solidity version as it negatively impacts submission grading
// SPDX-License-Identifier: MIT

import "@openzeppelin/contracts/access/Ownable.sol";
import "./YourToken.sol";

contract Vendor is Ownable {
    /////////////////
    /// Errors //////
    /////////////////

    error InvalidEthAmount();
    error InsufficientVendorTokenBalance(uint256 available, uint256 required);
    error EthTransferFailed(address to, uint256 amount);
    error InvalidTokenAmount();
    error InsufficientVendorEthBalance(uint256 available, uint256 required);

    //////////////////////
    /// State Variables //
    //////////////////////

    YourToken public immutable yourToken;

    // Fixed price: 1 ETH buys 100 tokens.
    // ETH (wei) and GLD both use 18 decimals, so the same ratio works on base units directly.
    uint256 public constant tokensPerEth = 100;

    ////////////////
    /// Events /////
    ////////////////

    event BuyTokens(address indexed buyer, uint256 amountOfETH, uint256 amountOfTokens);
    event SellTokens(address indexed seller, uint256 amountOfTokens, uint256 amountOfETH);

    ///////////////////
    /// Constructor ///
    ///////////////////

    constructor(address tokenAddress) Ownable(msg.sender) {
        yourToken = YourToken(tokenAddress);
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /// @notice Buy tokens by sending ETH (1 ETH = 100 GLD).
    function buyTokens() external payable {
        if (msg.value == 0) revert InvalidEthAmount();

        uint256 amountOfTokens = msg.value * tokensPerEth;
        uint256 vendorBalance = yourToken.balanceOf(address(this));
        if (vendorBalance < amountOfTokens) revert InsufficientVendorTokenBalance(vendorBalance, amountOfTokens);

        // The Vendor sends its own tokens, so a plain transfer() is enough.
        // OpenZeppelin's ERC20 reverts on failure instead of returning false.
        yourToken.transfer(msg.sender, amountOfTokens);

        emit BuyTokens(msg.sender, msg.value, amountOfTokens);
    }

    /// @notice Only the owner can take out all the ETH the Vendor has collected.
    function withdraw() external onlyOwner {
        uint256 amount = address(this).balance;

        // Use call instead of transfer(): transfer() only forwards 2300 gas and can fail.
        (bool success, ) = owner().call{ value: amount }("");
        if (!success) revert EthTransferFailed(owner(), amount);
    }

    /// @notice Sell tokens back to the Vendor for ETH.
    /// The caller must first call yourToken.approve(vendorAddress, amount) so the Vendor may pull the tokens.
    function sellTokens(uint256 amount) external {
        if (amount == 0) revert InvalidTokenAmount();

        // Inverse of the buy price: 100 tokens -> 1 ETH.
        uint256 amountOfETH = amount / tokensPerEth;
        uint256 vendorEthBalance = address(this).balance;
        if (vendorEthBalance < amountOfETH) revert InsufficientVendorEthBalance(vendorEthBalance, amountOfETH);

        // Pull the tokens first (this uses the allowance given by approve and reverts without it),
        // so every ETH payout below is already backed by tokens the Vendor received.
        yourToken.transferFrom(msg.sender, address(this), amount);

        (bool success, ) = msg.sender.call{ value: amountOfETH }("");
        if (!success) revert EthTransferFailed(msg.sender, amountOfETH);

        emit SellTokens(msg.sender, amount, amountOfETH);
    }
}
