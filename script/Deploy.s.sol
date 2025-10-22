// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/TokenVesting.sol";
import "../src/MockERC20.sol";

// 部署 TokenVesting 合约的脚本
contract DeployScript is Script {
    function run() external {
        // 从环境变量读取私钥
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        
        // 从环境变量读取参数（或使用默认值）
        address beneficiary = vm.envOr("BENEFICIARY", address(0x1234567890123456789012345678901234567890));
        address tokenAddress = vm.envOr("TOKEN_ADDRESS", address(0));
        uint256 totalAmount = vm.envOr("TOTAL_AMOUNT", uint256(1_000_000 * 10**18));

        vm.startBroadcast(deployerPrivateKey);

        MockERC20 token;
        
        // 如果没有提供代币地址，部署一个 MockERC20（仅测试用）
        if (tokenAddress == address(0)) {
            console.log("Deploying MockERC20...");
            token = new MockERC20();
            tokenAddress = address(token);
            console.log("MockERC20 deployed at:", tokenAddress);
            
            // Mint 代币给部署者
            token.mint(msg.sender, totalAmount);
            console.log("Minted", totalAmount, "tokens to deployer");
        } else {
            // 使用已存在的代币
            token = MockERC20(tokenAddress);
        }

        // 预先计算 TokenVesting 合约的地址
        // 使用 vm.computeCreateAddress 来计算即将部署的合约地址
        address predictedVestingAddress = vm.computeCreateAddress(msg.sender, vm.getNonce(msg.sender));
        
        // Approve 代币给即将部署的 TokenVesting 合约
        console.log("Approving tokens to predicted vesting address:", predictedVestingAddress);
        token.approve(predictedVestingAddress, totalAmount);

        // 部署 TokenVesting
        console.log("Deploying TokenVesting...");
        console.log("Beneficiary:", beneficiary);
        console.log("Token:", tokenAddress);
        console.log("Amount:", totalAmount);

        TokenVesting vesting = new TokenVesting(
            beneficiary,
            tokenAddress,
            totalAmount
        );
        
        // 验证地址是否正确预测
        require(address(vesting) == predictedVestingAddress, "Address prediction mismatch");

        console.log("TokenVesting deployed at:", address(vesting));
        console.log("Start time:", vesting.startTime());
        console.log("Cliff end:", vesting.cliffEnd());
        console.log("Vesting end:", vesting.vestingEnd());

        vm.stopBroadcast();
    }
}