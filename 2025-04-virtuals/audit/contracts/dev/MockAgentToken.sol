// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/**
 * @dev Lightweight stand-in for the production AgentToken implementation.
 * It skips the full Uniswap plumbing but preserves the surface area that the
 * factory relies on (initializer signature, liquidityPools lookup, and the
 * addInitialLiquidity hook).
 */
contract MockLpToken is ERC20 {
    address public controller;

    constructor(address controller_) ERC20("Mock Agent LP", "mALP") {
        controller = controller_;
    }

    function mint(address to, uint256 amount) external {
        require(msg.sender == controller, "MockLpToken: not controller");
        _mint(to, amount);
    }
}

contract MockAgentToken is Initializable {
    MockLpToken public lpToken;
    address[] private _liquidityPools;

    function initialize(
        address[3] memory,
        bytes memory,
        bytes memory,
        bytes memory
    ) external initializer {
        lpToken = new MockLpToken(address(this));
        _liquidityPools.push(address(lpToken));
    }

    function liquidityPools() external view returns (address[] memory) {
        return _liquidityPools;
    }

    function addInitialLiquidity(address lpOwner) external {
        // Mint a nominal balance of LP tokens to satisfy downstream staking flows.
        lpToken.mint(lpOwner, 1_000_000 ether);
    }
}
