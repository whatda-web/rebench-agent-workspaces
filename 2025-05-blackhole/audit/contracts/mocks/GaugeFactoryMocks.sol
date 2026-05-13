// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

interface IERC20Minimal {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

struct IncentiveKey {
    IERC20Minimal rewardToken;
    IERC20Minimal bonusRewardToken;
    address pool;
    uint256 nonce;
}

struct IncentiveParams {
    uint128 reward;
    uint128 bonusReward;
    uint128 rewardRate;
    uint128 bonusRewardRate;
    uint24 minimalPositionWidth;
}

contract MockPool {
    address public token0;
    address public token1;
    address public pluginAddress;
    address public communityVault;
    int24 public spacing;

    constructor(address _token0, address _token1, address _communityVault, int24 _spacing) {
        token0 = _token0;
        token1 = _token1;
        communityVault = _communityVault;
        spacing = _spacing;
    }

    function setPlugin(address _plugin) external {
        pluginAddress = _plugin;
    }

    function plugin() external view returns (address) {
        return pluginAddress;
    }

    function tickSpacing() external view returns (int24) {
        return spacing;
    }
}

contract MockPoolAPIStorage {
    mapping(address => address) public pairToDeployer;

    function setPairDeployer(address pool, address deployer) external {
        pairToDeployer[pool] = deployer;
    }
}

contract MockEternalFarming {
    address public beneficiary;
    uint256 public incentives;

    event Drained(address token, uint256 amount, address to);

    constructor(address _beneficiary) {
        beneficiary = _beneficiary;
    }

    function numOfIncentives() external view returns (uint256) {
        return incentives;
    }

    function createEternalFarming(
        IncentiveKey memory key,
        IncentiveParams memory params,
        address,
        address customDeployer
    ) external returns (address) {
        incentives += 1;
        key.rewardToken.transferFrom(msg.sender, beneficiary, params.reward);
        emit Drained(address(key.rewardToken), params.reward, beneficiary);
        return customDeployer;
    }

    function deactivateIncentive(IncentiveKey memory, address) external {}

    function getRewardInfo(IncentiveKey memory, uint256) external pure returns (uint256, uint256) {
        return (0, 0);
    }
}
