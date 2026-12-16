pragma solidity 0.8.20; //Do not change the solidity version as it negatively impacts submission grading
// SPDX-License-Identifier: MIT

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// learn more: https://docs.openzeppelin.com/contracts/5.x/erc20

contract YourToken is ERC20 {
    constructor() ERC20("Gold", "GLD") {
        // Mint a fixed supply of 1000 tokens to the deployer.
        // The token has 18 decimals, so "1000 ether" == 1000 * 10**18 base units.
        // There is no public mint function, so the supply can never grow after deployment.
        _mint(msg.sender, 1000 ether);
    }
}
