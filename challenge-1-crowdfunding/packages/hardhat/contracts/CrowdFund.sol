// SPDX-License-Identifier: MIT
pragma solidity 0.8.20; // Do not change the solidity version as it negatively impacts submission grading

import "hardhat/console.sol";
import "./FundingRecipient.sol";

/// @title CrowdFund - SpeedRunEthereum Challenge 1 (Crowdfunding App)
/// @notice Collects ETH from many people. After the deadline anyone can call execute():
///         if at least `threshold` ETH was collected, all of it goes to the FundingRecipient,
///         otherwise withdrawals are opened so every contributor can take back their own ETH.
contract CrowdFund {
    /////////////////
    /// Errors //////
    /////////////////

    error NotOpenToWithdraw();
    error WithdrawTransferFailed(address to, uint256 amount);
    error TooEarly(uint256 deadline, uint256 currentTimestamp);
    error AlreadyCompleted();

    //////////////////////
    /// State Variables //
    //////////////////////

    FundingRecipient public fundingRecipient;

    // How much ETH (in wei) each address has contributed, needed for refunds.
    mapping(address => uint256) public balances;

    // Becomes true only when execute() runs after the deadline and the threshold was NOT reached.
    bool public openToWithdraw;

    // Contributions are collected until this timestamp (fixed once, at deployment).
    // README Checkpoint 5: on a live testnet use a longer period than the local 30 seconds.
    uint256 public deadline = block.timestamp + 2 hours;

    // Minimum amount that must be collected for the funding to succeed.
    uint256 public constant threshold = 1 ether;

    ////////////////
    /// Events /////
    ////////////////

    // Emitted on every contribution: (contributor, amount in wei). The Contributions page reads it.
    event Contribution(address, uint256);

    ///////////////////
    /// Modifiers /////
    ///////////////////

    // Side quest "It's a trap!": once the recipient has been funded the campaign is over,
    // so contribute/withdraw/execute are blocked and no new ETH can get stuck in this contract.
    modifier notCompleted() {
        if (fundingRecipient.completed()) revert AlreadyCompleted();
        _;
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    constructor(address fundingRecipientAddress) {
        fundingRecipient = FundingRecipient(fundingRecipientAddress);
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /// @notice Send ETH to join the funding effort; the amount is added to your balance.
    function contribute() public payable notCompleted {
        balances[msg.sender] += msg.value;
        emit Contribution(msg.sender, msg.value);
    }

    /// @notice Take your contribution back. Only allowed after a failed campaign.
    function withdraw() public notCompleted {
        // Checks
        if (!openToWithdraw) revert NotOpenToWithdraw();

        // Effects: reset the balance BEFORE sending ETH (prevents reentrancy)
        uint256 balance = balances[msg.sender];
        balances[msg.sender] = 0;

        // Interactions: send the ETH last
        (bool success, ) = msg.sender.call{ value: balance }("");
        if (!success) revert WithdrawTransferFailed(msg.sender, balance);
    }

    /// @notice Anyone can call this after the deadline to finish the campaign.
    function execute() public notCompleted {
        if (block.timestamp <= deadline) revert TooEarly(deadline, block.timestamp);

        if (address(this).balance >= threshold) {
            // Success: forward all collected ETH to the recipient (it sets completed = true).
            fundingRecipient.complete{ value: address(this).balance }();
        } else {
            // Failure: let every contributor withdraw their own balance.
            openToWithdraw = true;
        }
    }

    /// @notice Plain ETH sent to the contract address (no function called) counts as a contribution.
    receive() external payable {
        contribute();
    }

    ////////////////////////
    /// View Functions /////
    ////////////////////////

    /// @notice Seconds left until the deadline, or 0 once the deadline has passed.
    function timeLeft() public view returns (uint256) {
        return deadline > block.timestamp ? deadline - block.timestamp : 0;
    }
}
