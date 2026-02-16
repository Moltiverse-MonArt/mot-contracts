// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract MOTBetting is ReentrancyGuard, Ownable {
    // Round structure
    struct Round {
        bool bettingOpen;
        bool resolved;
        uint256 winnerId;
        uint256 totalPool;
    }

    // State variables
    mapping(uint256 => Round) public rounds;
    mapping(uint256 => mapping(uint256 => uint256)) public submissionPools; // roundId => submissionId => totalBetAmount
    mapping(uint256 => mapping(address => mapping(uint256 => uint256))) public userBets; // roundId => user => submissionId => amount
    mapping(uint256 => mapping(address => bool)) public claimed; // roundId => user => hasClaimed

    uint256 public constant PLATFORM_FEE_PERCENT = 5;
    address public feeRecipient;

    // Events
    event RoundOpened(uint256 indexed roundId);
    event BetPlaced(uint256 indexed roundId, uint256 indexed submissionId, address indexed bettor, uint256 amount);
    event BettingClosed(uint256 indexed roundId);
    event RoundResolved(uint256 indexed roundId, uint256 indexed winnerId);
    event WinningsClaimed(uint256 indexed roundId, address indexed winner, uint256 amount);

    constructor() Ownable(msg.sender) {
        feeRecipient = msg.sender;
    }

    function openRound(uint256 roundId) external onlyOwner {
        require(!rounds[roundId].bettingOpen && !rounds[roundId].resolved, "Round already exists");
        rounds[roundId].bettingOpen = true;
        emit RoundOpened(roundId);
    }

    function placeBet(uint256 roundId, uint256 submissionId) external payable {
        require(rounds[roundId].bettingOpen, "Betting not open");
        require(msg.value > 0, "Bet must be > 0");

        submissionPools[roundId][submissionId] += msg.value;
        userBets[roundId][msg.sender][submissionId] += msg.value;
        rounds[roundId].totalPool += msg.value;

        emit BetPlaced(roundId, submissionId, msg.sender, msg.value);
    }

    function closeBetting(uint256 roundId) external onlyOwner {
        require(rounds[roundId].bettingOpen, "Betting not open");
        rounds[roundId].bettingOpen = false;
        emit BettingClosed(roundId);
    }

    function resolveRound(uint256 roundId, uint256 winnerId) external onlyOwner {
        require(!rounds[roundId].bettingOpen, "Close betting first");
        require(!rounds[roundId].resolved, "Already resolved");

        rounds[roundId].resolved = true;
        rounds[roundId].winnerId = winnerId;

        emit RoundResolved(roundId, winnerId);
    }

    function claimWinnings(uint256 roundId) external nonReentrant {
        Round storage round = rounds[roundId];

        // CHECKS
        require(round.resolved, "Round not resolved");
        require(!claimed[roundId][msg.sender], "Already claimed");

        uint256 userBet = userBets[roundId][msg.sender][round.winnerId];
        require(userBet > 0, "No winning bet");

        uint256 winningPool = submissionPools[roundId][round.winnerId];
        require(winningPool > 0, "Invalid winning pool");

        // Calculate winnings
        uint256 platformFee = (round.totalPool * PLATFORM_FEE_PERCENT) / 100;
        uint256 payoutPool = round.totalPool - platformFee;
        uint256 winnings = (payoutPool * userBet) / winningPool;

        // EFFECTS
        claimed[roundId][msg.sender] = true;

        // INTERACTIONS
        (bool success, ) = payable(msg.sender).call{value: winnings}("");
        require(success, "Transfer failed");

        emit WinningsClaimed(roundId, msg.sender, winnings);
    }

    function getOdds(uint256 roundId, uint256 submissionId) external view returns (uint256 numerator, uint256 denominator) {
        uint256 submissionPool = submissionPools[roundId][submissionId];
        if (submissionPool == 0) {
            return (0, 0);
        }
        return (rounds[roundId].totalPool, submissionPool);
    }

    function getRoundInfo(uint256 roundId) external view returns (
        bool bettingOpen,
        bool resolved,
        uint256 winnerId,
        uint256 totalPool
    ) {
        Round storage round = rounds[roundId];
        return (round.bettingOpen, round.resolved, round.winnerId, round.totalPool);
    }

    function getSubmissionPool(uint256 roundId, uint256 submissionId) external view returns (uint256) {
        return submissionPools[roundId][submissionId];
    }

    function getUserBet(uint256 roundId, address user, uint256 submissionId) external view returns (uint256) {
        return userBets[roundId][user][submissionId];
    }

    function withdrawFees() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No fees to withdraw");

        (bool success, ) = payable(feeRecipient).call{value: balance}("");
        require(success, "Transfer failed");
    }
}
