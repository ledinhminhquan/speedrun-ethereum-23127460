//SPDX-License-Identifier: MIT
pragma solidity >=0.8.0 <0.9.0;

import "./SimpleOracle.sol";
import { StatisticsUtils } from "../utils/StatisticsUtils.sol";

contract WhitelistOracle {
    using StatisticsUtils for uint256[];

    /////////////////
    /// Errors //////
    /////////////////

    error OnlyOwner();
    error IndexOutOfBounds();
    error NoOraclesAvailable();

    //////////////////////
    /// State Variables //
    //////////////////////

    address public owner;
    SimpleOracle[] public oracles;
    uint256 public constant STALE_DATA_WINDOW = 24 seconds;

    ////////////////
    /// Events /////
    ////////////////

    event OracleAdded(address oracleAddress, address oracleOwner);
    event OracleRemoved(address oracleAddress);

    ///////////////////
    /// Modifiers /////
    ///////////////////

    /**
     * @notice Modifier to restrict function access to the contract owner
     * @dev Currently disabled to make it easy for you to impersonate the owner
     */
    modifier onlyOwner() {
        // if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    constructor() {
        owner = msg.sender;
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /**
     * @notice Adds a new oracle to the whitelist by deploying a SimpleOracle contract (only contract owner)
     * @dev Creates a new SimpleOracle instance and adds it to the oracles array.
     * @param _owner The address that will own the newly created oracle and can update its price
     */
    function addOracle(address _owner) public onlyOwner {
        // Factory pattern: this contract deploys a new SimpleOracle owned by _owner
        SimpleOracle newOracle = new SimpleOracle(_owner);
        oracles.push(newOracle);

        emit OracleAdded(address(newOracle), _owner);
    }

    /**
     * @notice Removes an oracle from the whitelist by its array index (only contract owner)
     * @dev Uses swap-and-pop pattern for gas-efficient removal. Order is not preserved.
     *      Reverts with IndexOutOfBounds, if the provided index is >= oracles.length.
     * @param index The index of the oracle to remove from the oracles array
     */
    function removeOracle(uint256 index) public onlyOwner {
        if (index >= oracles.length) revert IndexOutOfBounds();

        // Remember the address before it is overwritten, so we can emit it
        address oracleAddress = address(oracles[index]);

        // Swap-and-pop: move the last element into the removed slot, then shrink the array (O(1))
        uint256 lastIndex = oracles.length - 1;
        if (index != lastIndex) {
            oracles[index] = oracles[lastIndex];
        }
        oracles.pop();

        emit OracleRemoved(oracleAddress);
    }

    /**
     * @notice Returns the aggregated price from all active oracles using median calculation
     * @dev Filters oracles with timestamps older than STALE_DATA_WINDOW, then calculates median
     *      of remaining valid prices. Uses StatisticsUtils for sorting and median calculation.
     * @return The median price from all active oracles
     */
    function getPrice() public view returns (uint256) {
        if (oracles.length == 0) revert NoOraclesAvailable();

        // 1. Collect only the fresh prices (updated less than STALE_DATA_WINDOW ago)
        uint256[] memory prices = new uint256[](oracles.length);
        uint256 validCount = 0;
        for (uint256 i = 0; i < oracles.length; i++) {
            (uint256 price, uint256 timestamp) = oracles[i].getPrice();
            if (_isFresh(timestamp)) {
                prices[validCount] = price;
                validCount++;
            }
        }

        // Every oracle is stale: there is no trustworthy price right now
        if (validCount == 0) revert NoOraclesAvailable();

        // 2. Copy the fresh prices into an array of the exact size
        uint256[] memory validPrices = new uint256[](validCount);
        for (uint256 i = 0; i < validCount; i++) {
            validPrices[i] = prices[i];
        }

        // 3. Median of the sorted prices: one extreme (outlier) value cannot move it much
        validPrices.sort();
        return validPrices.getMedian();
    }

    /**
     * @notice Returns the addresses of all oracles that have updated their price within the last STALE_DATA_WINDOW
     * @dev Iterates through all oracles and filters those with recent timestamps (within STALE_DATA_WINDOW).
     *      Uses a temporary array to collect active nodes, then creates a right-sized return array
     *      for gas optimization.
     * @return An array of addresses representing the currently active oracle contracts
     */
    function getActiveOracleNodes() public view returns (address[] memory) {
        address[] memory tempNodes = new address[](oracles.length);
        uint256 count = 0;
        for (uint256 i = 0; i < oracles.length; i++) {
            (, uint256 timestamp) = oracles[i].getPrice();
            if (_isFresh(timestamp)) {
                tempNodes[count] = address(oracles[i]);
                count++;
            }
        }

        // Return a right-sized array (no empty slots at the end)
        address[] memory activeNodes = new address[](count);
        for (uint256 i = 0; i < count; i++) {
            activeNodes[i] = tempNodes[i];
        }
        return activeNodes;
    }

    ////////////////////////////
    /// Internal Functions /////
    ////////////////////////////

    /**
     * @notice A price is fresh when it was updated less than STALE_DATA_WINDOW seconds ago
     * @param timestamp The time the price was last updated (0 if it was never set)
     */
    function _isFresh(uint256 timestamp) internal view returns (bool) {
        return block.timestamp - timestamp < STALE_DATA_WINDOW;
    }
}
