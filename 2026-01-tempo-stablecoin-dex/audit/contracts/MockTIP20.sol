// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockTIP20 is ERC20 {
    address public immutable minter;

    constructor() ERC20("Mock TIP-20 USD", "mUSD") {
        minter = msg.sender;
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        require(msg.sender == minter, "MockTIP20: not minter");
        _mint(to, amount);
    }
}

