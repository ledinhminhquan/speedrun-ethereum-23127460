// SPDX-License-Identifier: MIT
pragma solidity 0.8.20; //Do not change the solidity version as it negatively impacts submission grading

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title DEX - a minimal constant product market maker (x * y = k), like Uniswap v2
 * @notice The contract holds reserves of ETH and $BAL. Anyone can swap one asset for the other,
 * and the price comes from the ratio of the two reserves. Liquidity providers own "liquidity"
 * shares that represent their part of both reserves (and of the 0.3% trading fees).
 */
contract DEX {
    /////////////////
    /// Errors //////
    /////////////////

    error DexAlreadyInitialized();
    error TokenTransferFailed();
    error InvalidEthAmount();
    error InvalidTokenAmount();
    error InsufficientTokenBalance(uint256 available, uint256 required);
    error InsufficientTokenAllowance(uint256 available, uint256 required);
    error EthTransferFailed(address to, uint256 amount);
    error InsufficientLiquidity(uint256 available, uint256 required);

    //////////////////////
    /// State Variables //
    //////////////////////

    IERC20 public immutable token; // the $BAL token traded against ETH
    uint256 public totalLiquidity; // total liquidity shares of the pool
    mapping(address => uint256) public liquidity; // liquidity shares owned by each provider

    ////////////////
    /// Events /////
    ////////////////

    event EthToTokenSwap(address swapper, uint256 tokenOutput, uint256 ethInput);
    event TokenToEthSwap(address swapper, uint256 tokensInput, uint256 ethOutput);
    event LiquidityProvided(address liquidityProvider, uint256 liquidityMinted, uint256 ethInput, uint256 tokensInput);
    event LiquidityRemoved(
        address liquidityRemover,
        uint256 liquidityWithdrawn,
        uint256 tokensOutput,
        uint256 ethOutput
    );

    ///////////////////
    /// Constructor ///
    ///////////////////

    constructor(address tokenAddr) {
        token = IERC20(tokenAddr);
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /**
     * @notice Seeds the empty pool with ETH (msg.value) and `tokens` $BAL. Works only once.
     * @dev The caller must first call `approve(DEX, tokens)` on the Balloons contract.
     */
    function init(uint256 tokens) public payable returns (uint256 initialLiquidity) {
        if (totalLiquidity != 0) revert DexAlreadyInitialized();
        if (msg.value == 0) revert InvalidEthAmount();
        if (tokens == 0) revert InvalidTokenAmount();

        // msg.value is already part of the balance when the function body runs.
        initialLiquidity = address(this).balance;
        totalLiquidity = initialLiquidity;
        liquidity[msg.sender] = initialLiquidity; // the first provider owns 100% of the pool

        if (!token.transferFrom(msg.sender, address(this), tokens)) revert TokenTransferFailed();
        return initialLiquidity;
    }

    /**
     * @notice Constant product price with a 0.3% fee: how much y you get for `xInput` of x.
     * @dev From (x + dx) * (y - dy) = x * y  =>  dy = dx * y / (x + dx), where dx is the input after the fee.
     * Solidity has no decimals, so the fee is applied as 997/1000 (= 99.7% of the input is traded).
     */
    function price(uint256 xInput, uint256 xReserves, uint256 yReserves) public pure returns (uint256 yOutput) {
        uint256 xInputWithFee = xInput * 997;
        uint256 numerator = xInputWithFee * yReserves;
        uint256 denominator = (xReserves * 1000) + xInputWithFee;
        return numerator / denominator;
    }

    /// @notice Returns the liquidity shares owned by `lp`.
    function getLiquidity(address lp) public view returns (uint256 lpLiquidity) {
        return liquidity[lp];
    }

    /// @notice Swaps the ETH sent with the call for $BAL.
    function ethToToken() public payable returns (uint256 tokenOutput) {
        if (msg.value == 0) revert InvalidEthAmount();

        // Reserves BEFORE the swap: msg.value is already in the balance, so subtract it.
        uint256 ethReserve = address(this).balance - msg.value;
        uint256 tokenReserve = token.balanceOf(address(this));
        tokenOutput = price(msg.value, ethReserve, tokenReserve);

        if (!token.transfer(msg.sender, tokenOutput)) revert TokenTransferFailed();
        emit EthToTokenSwap(msg.sender, tokenOutput, msg.value);
        return tokenOutput;
    }

    /**
     * @notice Swaps `tokenInput` $BAL for ETH.
     * @dev The caller must first call `approve(DEX, tokenInput)` on the Balloons contract.
     */
    function tokenToEth(uint256 tokenInput) public returns (uint256 ethOutput) {
        if (tokenInput == 0) revert InvalidTokenAmount();
        uint256 userBalance = token.balanceOf(msg.sender);
        if (userBalance < tokenInput) revert InsufficientTokenBalance(userBalance, tokenInput);
        uint256 userAllowance = token.allowance(msg.sender, address(this));
        if (userAllowance < tokenInput) revert InsufficientTokenAllowance(userAllowance, tokenInput);

        // Reserves BEFORE the swap (the tokens have not been pulled yet).
        uint256 tokenReserve = token.balanceOf(address(this));
        ethOutput = price(tokenInput, tokenReserve, address(this).balance);

        // Pull the tokens first and send ETH last: the ETH `call` can run code of the receiver,
        // so by then the pool must already be in its final, consistent state.
        if (!token.transferFrom(msg.sender, address(this), tokenInput)) revert TokenTransferFailed();
        (bool sent, ) = msg.sender.call{ value: ethOutput }("");
        if (!sent) revert EthTransferFailed(msg.sender, ethOutput);

        emit TokenToEthSwap(msg.sender, tokenInput, ethOutput);
        return ethOutput;
    }

    /**
     * @notice Adds liquidity: takes ETH (msg.value) plus $BAL at the current pool ratio and mints shares.
     * @dev The caller must first approve the DEX to spend enough $BAL.
     */
    function deposit() public payable returns (uint256 tokensDeposited) {
        if (msg.value == 0) revert InvalidEthAmount();

        // Reserves BEFORE the deposit.
        uint256 ethReserve = address(this).balance - msg.value;
        uint256 tokenReserve = token.balanceOf(address(this));

        // Keep the ratio tokenReserve / ethReserve unchanged. Integer division rounds down,
        // so add 1 wei of token to round up in favour of the pool.
        tokensDeposited = (msg.value * tokenReserve) / ethReserve + 1;

        uint256 userBalance = token.balanceOf(msg.sender);
        if (userBalance < tokensDeposited) revert InsufficientTokenBalance(userBalance, tokensDeposited);
        uint256 userAllowance = token.allowance(msg.sender, address(this));
        if (userAllowance < tokensDeposited) revert InsufficientTokenAllowance(userAllowance, tokensDeposited);

        // New shares are proportional to the ETH added: msg.value / ethReserve of the existing shares.
        uint256 liquidityMinted = (msg.value * totalLiquidity) / ethReserve;
        liquidity[msg.sender] += liquidityMinted;
        totalLiquidity += liquidityMinted;

        if (!token.transferFrom(msg.sender, address(this), tokensDeposited)) revert TokenTransferFailed();
        emit LiquidityProvided(msg.sender, liquidityMinted, msg.value, tokensDeposited);
        return tokensDeposited;
    }

    /**
     * @notice Burns `amount` liquidity shares and returns the same fraction of both reserves.
     */
    function withdraw(uint256 amount) public returns (uint256 ethAmount, uint256 tokenAmount) {
        uint256 userLiquidity = liquidity[msg.sender];
        if (userLiquidity < amount) revert InsufficientLiquidity(userLiquidity, amount);

        uint256 ethReserve = address(this).balance;
        uint256 tokenReserve = token.balanceOf(address(this));

        // The caller gets amount / totalLiquidity of each reserve.
        ethAmount = (amount * ethReserve) / totalLiquidity;
        tokenAmount = (amount * tokenReserve) / totalLiquidity;

        // Effects before interactions: burn the shares first.
        liquidity[msg.sender] = userLiquidity - amount;
        totalLiquidity -= amount;

        // Send the tokens first and the ETH last, so a re-entrant call from the receiver
        // can never see a pool that has paid the ETH but still holds the tokens.
        if (!token.transfer(msg.sender, tokenAmount)) revert TokenTransferFailed();
        (bool sent, ) = msg.sender.call{ value: ethAmount }("");
        if (!sent) revert EthTransferFailed(msg.sender, ethAmount);

        emit LiquidityRemoved(msg.sender, amount, tokenAmount, ethAmount);
        return (ethAmount, tokenAmount);
    }
}
