// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0 <0.9.0;

import { ORA } from "./OracleToken.sol";
import { StatisticsUtils } from "../utils/StatisticsUtils.sol";

contract StakingOracle {
    using StatisticsUtils for uint256[];

    /////////////////
    /// Errors //////
    /////////////////

    error NodeNotRegistered();
    error InsufficientStake();
    error NodeAlreadyRegistered();
    error NoRewardsAvailable();
    error OnlyPastBucketsAllowed();
    error NodeAlreadySlashed();
    error AlreadyReportedInCurrentBucket();
    error NotDeviated();
    error WaitingPeriodNotOver();
    error InvalidPrice();
    error IndexOutOfBounds();
    error NodeNotAtGivenIndex();
    error TransferFailed();
    error MedianNotRecorded();
    error BucketMedianAlreadyRecorded();
    error NodeDidNotReport();

    //////////////////////
    /// State Variables //
    //////////////////////

    ORA public oracleToken;

    struct OracleNode {
        uint256 stakedAmount;
        uint256 lastReportedBucket;
        uint256 reportCount;
        uint256 claimedReportCount;
        uint256 firstBucket; // bucket when node registered
        bool active;
    }

    struct BlockBucket {
        mapping(address => bool) slashedOffenses;
        address[] reporters;
        uint256[] prices;
        uint256 medianPrice;
    }

    mapping(address => OracleNode) public nodes;
    mapping(uint256 => BlockBucket) public blockBuckets; // one bucket per 24 blocks
    address[] public nodeAddresses;

    uint256 public constant MINIMUM_STAKE = 100 ether;
    uint256 public constant BUCKET_WINDOW = 24; // 24 blocks
    uint256 public constant SLASHER_REWARD_PERCENTAGE = 10;
    uint256 public constant REWARD_PER_REPORT = 1 ether; // ORA Token reward per report
    uint256 public constant INACTIVITY_PENALTY = 1 ether;
    uint256 public constant MISREPORT_PENALTY = 100 ether;
    uint256 public constant MAX_DEVIATION_BPS = 1000; // 10% default threshold
    uint256 public constant WAITING_PERIOD = 2; // 2 buckets after last report before exit allowed

    ////////////////
    /// Events /////
    ////////////////

    event NodeRegistered(address indexed node, uint256 stakedAmount);
    event PriceReported(address indexed node, uint256 price, uint256 bucketNumber);
    event BucketMedianRecorded(uint256 indexed bucketNumber, uint256 medianPrice);
    event NodeSlashed(address indexed node, uint256 amount);
    event NodeRewarded(address indexed node, uint256 amount);
    event StakeAdded(address indexed node, uint256 amount);
    event NodeExited(address indexed node, uint256 amount);

    ///////////////////
    /// Modifiers /////
    ///////////////////

    /**
     * @notice Modifier to restrict function access to registered oracle nodes
     * @dev Checks if the sender has a registered node in the mapping
     */
    modifier onlyNode() {
        if (nodes[msg.sender].active == false) revert NodeNotRegistered();
        _;
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    constructor(address oraTokenAddress) {
        oracleToken = ORA(payable(oraTokenAddress));
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /**
     * @notice Registers a new oracle node with initial ORA token stake
     * @dev Creates a new OracleNode struct and adds the sender to the nodeAddresses array.
     *      Requires minimum stake amount and prevents duplicate registrations.
     */
    function registerNode(uint256 amount) public {
        if (amount < MINIMUM_STAKE) revert InsufficientStake();
        if (nodes[msg.sender].active) revert NodeAlreadyRegistered();

        // Pull the stake from the caller (the caller must approve this contract first)
        bool success = oracleToken.transferFrom(msg.sender, address(this), amount);
        if (!success) revert TransferFailed();

        nodes[msg.sender] = OracleNode({
            stakedAmount: amount,
            lastReportedBucket: 0,
            reportCount: 0,
            claimedReportCount: 0,
            firstBucket: getCurrentBucketNumber(),
            active: true
        });
        nodeAddresses.push(msg.sender);

        emit NodeRegistered(msg.sender, amount);
    }

    /**
     * @notice Updates the price reported by an oracle node (only registered nodes)
     * @dev Updates the node's lastReportedBucket and price in that bucket. Requires sufficient stake.
     * @param price The new price value to report
     */
    function reportPrice(uint256 price) public onlyNode {
        if (price == 0) revert InvalidPrice();
        // Nodes that missed too many buckets lose effective stake and may no longer report
        if (getEffectiveStake(msg.sender) < MINIMUM_STAKE) revert InsufficientStake();

        OracleNode storage node = nodes[msg.sender];
        uint256 currentBucket = getCurrentBucketNumber();
        if (node.lastReportedBucket == currentBucket) revert AlreadyReportedInCurrentBucket();

        // Reporter and price are pushed at the SAME index: slashNode relies on this reportIndex
        BlockBucket storage bucket = blockBuckets[currentBucket];
        bucket.reporters.push(msg.sender);
        bucket.prices.push(price);

        node.lastReportedBucket = currentBucket;
        node.reportCount++;

        emit PriceReported(msg.sender, price, currentBucket);
    }

    /**
     * @notice Allows active and inactive nodes to claim accumulated ORA token rewards
     * @dev Calculates rewards based on time elapsed since last claim.
     */
    function claimReward() public {
        OracleNode storage node = nodes[msg.sender];
        uint256 delta = node.reportCount - node.claimedReportCount;
        if (delta == 0) revert NoRewardsAvailable();

        // Update state BEFORE minting (checks-effects-interactions) so rewards cannot be claimed twice
        node.claimedReportCount = node.reportCount;

        uint256 reward = delta * REWARD_PER_REPORT;
        oracleToken.mint(msg.sender, reward);

        emit NodeRewarded(msg.sender, reward);
    }

    /**
     * @notice Allows a registered node to increase its ORA token stake
     */
    function addStake(uint256 amount) public onlyNode {
        if (amount == 0) revert InsufficientStake();

        // Same approve + transferFrom flow as registerNode
        bool success = oracleToken.transferFrom(msg.sender, address(this), amount);
        if (!success) revert TransferFailed();

        nodes[msg.sender].stakedAmount += amount;

        emit StakeAdded(msg.sender, amount);
    }

    /**
     * @notice Records the median price for a bucket once sufficient reports are available
     * @dev Anyone who uses the oracle's price feed can call this function to record the median price for a bucket.
     * @param bucketNumber The bucket number to finalize
     */
    function recordBucketMedian(uint256 bucketNumber) public {
        BlockBucket storage bucket = blockBuckets[bucketNumber];
        if (bucket.medianPrice != 0) revert BucketMedianAlreadyRecorded();
        // The current bucket can still receive reports, so only past buckets can be finalized
        if (bucketNumber >= getCurrentBucketNumber()) revert OnlyPastBucketsAllowed();

        // Sort a MEMORY copy: the storage order must stay unchanged because slashing uses report indices
        uint256[] memory prices = bucket.prices;
        prices.sort();
        bucket.medianPrice = prices.getMedian();

        emit BucketMedianRecorded(bucketNumber, bucket.medianPrice);
    }

    /**
     * @notice Slashes a node for giving a price that is deviated too far from the average
     * @param nodeToSlash The address of the node to slash
     * @param bucketNumber The bucket number to slash the node from
     * @param reportIndex The index of node in the prices and reporters arrays
     * @param nodeAddressesIndex The index of the node to slash in the nodeAddresses array
     */
    function slashNode(
        address nodeToSlash,
        uint256 bucketNumber,
        uint256 reportIndex,
        uint256 nodeAddressesIndex
    ) public {
        if (!nodes[nodeToSlash].active) revert NodeNotRegistered();
        if (bucketNumber >= getCurrentBucketNumber()) revert OnlyPastBucketsAllowed();

        BlockBucket storage bucket = blockBuckets[bucketNumber];
        // Slashing compares against the recorded median, so the bucket must be finalized first
        if (bucket.medianPrice == 0) revert MedianNotRecorded();
        // One punishment per node per bucket
        if (bucket.slashedOffenses[nodeToSlash]) revert NodeAlreadySlashed();

        // The indices are looked up off-chain; here we only verify them (no loop on-chain)
        if (reportIndex >= bucket.reporters.length) revert IndexOutOfBounds();
        if (bucket.reporters[reportIndex] != nodeToSlash) revert NodeNotAtGivenIndex();

        uint256 reportedPrice = bucket.prices[reportIndex];
        if (reportedPrice == 0) revert NodeDidNotReport();
        // Strictly more than MAX_DEVIATION_BPS (10%) away from the median
        if (!_checkPriceDeviated(reportedPrice, bucket.medianPrice)) revert NotDeviated();

        // Effects: mark the offense and cut the stake (never more than what is staked)
        bucket.slashedOffenses[nodeToSlash] = true;
        OracleNode storage node = nodes[nodeToSlash];
        uint256 penalty = MISREPORT_PENALTY > node.stakedAmount ? node.stakedAmount : MISREPORT_PENALTY;
        node.stakedAmount -= penalty;

        // A node without stake is removed from the active node list
        if (node.stakedAmount == 0) {
            _removeNode(nodeToSlash, nodeAddressesIndex);
            emit NodeExited(nodeToSlash, 0);
        }

        // Interaction: the slasher earns a percentage of the penalty (incentive to watch the oracle)
        uint256 reward = (penalty * SLASHER_REWARD_PERCENTAGE) / 100;
        bool success = oracleToken.transfer(msg.sender, reward);
        if (!success) revert TransferFailed();

        emit NodeSlashed(nodeToSlash, penalty);
    }

    /**
     * @notice Allows a registered node to exit the system and withdraw their stake
     * @dev Removes the node from the system and sends the stake to the node.
     *      Requires that the the initial waiting period has passed to ensure the
     *      node has been slashed if it reported a bad price before allowing it to exit.
     * @param index The index of the node to remove in nodeAddresses
     */
    function exitNode(uint256 index) public onlyNode {
        OracleNode storage node = nodes[msg.sender];
        // Waiting period: a node cannot report a bad price and leave before it can be slashed
        if (node.lastReportedBucket + WAITING_PERIOD > getCurrentBucketNumber()) revert WaitingPeriodNotOver();

        // Read the effective stake BEFORE removal (an inactive node has an effective stake of 0)
        uint256 stake = getEffectiveStake(msg.sender);
        _removeNode(msg.sender, index);
        node.stakedAmount = 0;

        bool success = oracleToken.transfer(msg.sender, stake);
        if (!success) revert TransferFailed();

        emit NodeExited(msg.sender, stake);
    }

    ////////////////////////
    /// View Functions /////
    ////////////////////////

    /**
     * @notice Returns the current bucket number
     * @dev Returns the current bucket number based on the block number
     * @return The current bucket number
     */
    function getCurrentBucketNumber() public view returns (uint256) {
        return (block.number / BUCKET_WINDOW) + 1;
    }

    /**
     * @notice Returns the list of registered oracle node addresses
     * @return Array of registered oracle node addresses
     */
    function getNodeAddresses() public view returns (address[] memory) {
        return nodeAddresses;
    }

    /**
     * @notice Returns the stored median price from the most recently completed bucket
     * @dev Requires that the median for the bucket be recorded via recordBucketMedian
     * @return The median price for the last finalized bucket
     */
    function getLatestPrice() public view returns (uint256) {
        // The most recent completed bucket is the one right before the current bucket
        return getPastPrice(getCurrentBucketNumber() - 1);
    }

    /**
     * @notice Returns the stored median price from a specified bucket
     * @param bucketNumber The bucket number to read the median price from
     * @return The median price stored for the bucket
     */
    function getPastPrice(uint256 bucketNumber) public view returns (uint256) {
        uint256 medianPrice = blockBuckets[bucketNumber].medianPrice;
        if (medianPrice == 0) revert MedianNotRecorded();
        return medianPrice;
    }

    /**
     * @notice Returns the price and slashed status of a node at a given bucket
     * @param nodeAddress The address of the node to get the data for
     * @param bucketNumber The bucket number to get the data from
     * @return price The price of the node at the specified bucket
     * @return slashed The slashed status of the node at the specified bucket
     */
    function getSlashedStatus(
        address nodeAddress,
        uint256 bucketNumber
    ) public view returns (uint256 price, bool slashed) {
        BlockBucket storage bucket = blockBuckets[bucketNumber];
        for (uint256 i = 0; i < bucket.reporters.length; i++) {
            if (bucket.reporters[i] == nodeAddress) {
                price = bucket.prices[i];
                slashed = bucket.slashedOffenses[nodeAddress];
            }
        }
        // If the node did not report in this bucket, the defaults (0, false) are returned
    }

    /**
     * @notice Returns the effective stake accounting for inactivity penalties via missed buckets
     * @dev Effective stake = stakedAmount - (missedBuckets * INACTIVITY_PENALTY), floored at 0
     */
    function getEffectiveStake(address nodeAddress) public view returns (uint256) {
        OracleNode memory node = nodes[nodeAddress];
        if (!node.active) return 0;

        uint256 currentBucket = getCurrentBucketNumber();
        // One report is expected for every FULLY completed bucket since registration (not the current one)
        uint256 expectedReports = currentBucket - node.firstBucket;

        // A report made in the current bucket does not count yet: that bucket is still in progress
        uint256 completedReports = node.reportCount;
        if (node.lastReportedBucket == currentBucket && completedReports > 0) {
            completedReports -= 1;
        }
        if (completedReports >= expectedReports) return node.stakedAmount; // no missed buckets

        uint256 penalty = (expectedReports - completedReports) * INACTIVITY_PENALTY;
        if (penalty > node.stakedAmount) return 0; // floored at zero
        return node.stakedAmount - penalty;
    }

    /**
     * @notice Returns the addresses of nodes in a bucket whose reported price deviates beyond the threshold
     * @param bucketNumber The bucket number to get the outliers from
     * @return Array of node addresses considered outliers
     */
    function getOutlierNodes(uint256 bucketNumber) public view returns (address[] memory) {
        BlockBucket storage bucket = blockBuckets[bucketNumber];
        if (bucket.medianPrice == 0) revert MedianNotRecorded();

        // Temporary array with the maximum possible size
        address[] memory tempOutliers = new address[](bucket.reporters.length);
        uint256 count = 0;
        for (uint256 i = 0; i < bucket.reporters.length; i++) {
            address reporter = bucket.reporters[i];
            if (bucket.slashedOffenses[reporter]) continue; // already punished for this bucket
            if (_checkPriceDeviated(bucket.prices[i], bucket.medianPrice)) {
                tempOutliers[count] = reporter;
                count++;
            }
        }

        // Trim to the real number of outliers (no empty address slots)
        address[] memory outliers = new address[](count);
        for (uint256 i = 0; i < count; i++) {
            outliers[i] = tempOutliers[i];
        }
        return outliers;
    }

    //////////////////////////
    /// Internal Functions ///
    //////////////////////////

    /**
     * @notice Removes a node from the nodeAddresses array
     * @param nodeAddress The address of the node to remove
     * @param index The index of the node to remove
     */
    function _removeNode(address nodeAddress, uint256 index) internal {
        if (index >= nodeAddresses.length) revert IndexOutOfBounds();
        if (nodeAddresses[index] != nodeAddress) revert NodeNotAtGivenIndex();

        // Swap-and-pop keeps the array packed in O(1) (order is not preserved)
        nodeAddresses[index] = nodeAddresses[nodeAddresses.length - 1];
        nodeAddresses.pop();

        nodes[nodeAddress].active = false;
    }

    /**
     * @notice Checks if the price deviation is greater than the threshold
     * @param reportedPrice The price reported by the node
     * @param medianPrice The average price of the bucket
     * @return True if the price deviation is greater than the threshold, false otherwise
     */
    function _checkPriceDeviated(uint256 reportedPrice, uint256 medianPrice) internal pure returns (bool) {
        // Absolute difference |reported - median|
        uint256 deviation = reportedPrice > medianPrice ? reportedPrice - medianPrice : medianPrice - reportedPrice;
        // Convert to basis points (10_000 bps = 100%, so 1000 bps = 10%)
        uint256 deviationBps = (deviation * 10_000) / medianPrice;
        // Strictly greater: exactly 10% is still accepted
        return deviationBps > MAX_DEVIATION_BPS;
    }
}
