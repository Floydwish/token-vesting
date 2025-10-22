// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// MockERC20 - 测试用 ERC20 代币，具有 mint 功能
contract MockERC20 is ERC20 {
    constructor() ERC20("Mock Token", "MOCK") {
        // 构造函数留空，通过 mint 函数创建代币
    }

    // 铸造代币到指定地址
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}