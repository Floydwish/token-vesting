// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/TokenVesting.sol";
import "../src/MockERC20.sol";

// TokenVesting 测试合约，使用 Foundry 的时间模拟功能测试 Vesting 合约
contract TokenVestingTest is Test {
    TokenVesting public vesting;
    MockERC20 public token;
    
    address public beneficiary = address(0x1);
    address public deployer = address(this);
    uint256 public constant TOTAL_AMOUNT = 1_000_000 * 10**18; // 100 万代币
    
    uint256 public constant ONE_MONTH = 30 days;
    uint256 public constant CLIFF_DURATION = 12 * 30 days;  // 12 个月
    uint256 public constant VESTING_DURATION = 24 * 30 days; // 24 个月

    // 每次测试前的设置
    function setUp() public {
        // 1. 部署 MockERC20
        token = new MockERC20();
        
        // 2. 给部署者 mint 代币
        token.mint(deployer, TOTAL_AMOUNT);
        
        // 3. 预先计算 TokenVesting 合约的地址
        // 使用 vm.computeCreateAddress 来计算即将部署的合约地址
        address predictedVestingAddress = vm.computeCreateAddress(address(this), vm.getNonce(address(this)));
        
        // 4. Approve 代币给即将部署的 TokenVesting 合约
        token.approve(predictedVestingAddress, TOTAL_AMOUNT);
        
        // 5. 部署 TokenVesting（构造函数会自动转入代币）
        vesting = new TokenVesting(beneficiary, address(token), TOTAL_AMOUNT);
        
        // 6. 验证地址是否正确预测
        require(address(vesting) == predictedVestingAddress, "Address prediction mismatch");
    }

    // 测试初始化状态
    function testInitialState() public view {
        assertEq(vesting.beneficiary(), beneficiary);
        assertEq(address(vesting.token()), address(token));
        assertEq(vesting.totalAmount(), TOTAL_AMOUNT);
        assertEq(vesting.released(), 0);
        assertEq(vesting.contractBalance(), TOTAL_AMOUNT);
        assertEq(vesting.vestedAmount(), 0);
    }

    // 测试：Cliff 期内不能释放代币
    function testCannotReleaseBeforeCliff() public {
        // 前进到第 6 个月（还在 Cliff 期内）
        vm.warp(block.timestamp + 180 days);
        
        // 验证没有可释放的代币
        assertEq(vesting.vestedAmount(), 0);
        assertEq(vesting.releasableAmount(), 0);
        
        // 尝试释放应该失败
        vm.expectRevert("TokenVesting: no tokens to release");
        vesting.release();
    }

    // 测试：Cliff 结束时刻（第 12 个月末）
    function testReleaseAtCliffEnd() public {
        // 前进到 Cliff 结束时刻
        vm.warp(block.timestamp + CLIFF_DURATION);
        
        // Cliff 刚结束，线性释放刚开始，应该是 0
        assertEq(vesting.vestedAmount(), 0);
        
        // 尝试释放应该失败（没有可释放的）
        vm.expectRevert("TokenVesting: no tokens to release");
        vesting.release();
    }

    // 测试：第 13 个月（线性释放开始 1 个月后）
    function testReleaseAt13thMonth() public {
        // 前进到第 13 个月（Cliff + 1 个月）
        vm.warp(block.timestamp + CLIFF_DURATION + ONE_MONTH);
        
        // 应该解锁 1/24
        uint256 expectedVested = TOTAL_AMOUNT / 24;
        assertEq(vesting.vestedAmount(), expectedVested);
        
        // 释放代币
        uint256 beneficiaryBalanceBefore = token.balanceOf(beneficiary);
        vesting.release();
        uint256 beneficiaryBalanceAfter = token.balanceOf(beneficiary);
        
        assertEq(beneficiaryBalanceAfter - beneficiaryBalanceBefore, expectedVested);
        assertEq(vesting.released(), expectedVested);
    }

    // 测试：第 18 个月（线性释放 6 个月后）
    function testReleaseAt18thMonth() public {
        // 前进到第 18 个月
        vm.warp(block.timestamp + CLIFF_DURATION + 6 * ONE_MONTH);
        
        // 应该解锁 6/24 = 1/4
        uint256 expectedVested = (TOTAL_AMOUNT * 6 * ONE_MONTH) / VESTING_DURATION;
        assertApproxEqAbs(vesting.vestedAmount(), expectedVested, 1e18); // 允许小误差
        
        // 释放代币
        vesting.release();
        assertApproxEqAbs(vesting.released(), expectedVested, 1e18);
    }

    // 测试：第 24 个月（线性释放 12 个月后，释放一半）
    function testReleaseAt24thMonth() public {
        // 前进到第 24 个月
        vm.warp(block.timestamp + CLIFF_DURATION + 12 * ONE_MONTH);
        
        // 应该解锁 12/24 = 1/2
        uint256 expectedVested = TOTAL_AMOUNT / 2;
        assertApproxEqAbs(vesting.vestedAmount(), expectedVested, 1e18);
        
        vesting.release();
        assertApproxEqAbs(vesting.released(), expectedVested, 1e18);
    }

    // 测试：第 36 个月（完全解锁）
    function testReleaseAt36thMonth() public {
        // 前进到第 36 个月
        vm.warp(block.timestamp + CLIFF_DURATION + VESTING_DURATION);
        
        // 应该全部解锁
        assertEq(vesting.vestedAmount(), TOTAL_AMOUNT);
        
        vesting.release();
        assertEq(vesting.released(), TOTAL_AMOUNT);
        assertEq(token.balanceOf(beneficiary), TOTAL_AMOUNT);
        assertEq(vesting.contractBalance(), 0);
    }

    // 测试：超过结束时间后
    function testReleaseAfterVestingEnd() public {
        // 前进到第 50 个月（远超结束时间）
        vm.warp(block.timestamp + CLIFF_DURATION + VESTING_DURATION + 365 days);
        
        // 仍然只能解锁总量
        assertEq(vesting.vestedAmount(), TOTAL_AMOUNT);
        
        vesting.release();
        assertEq(token.balanceOf(beneficiary), TOTAL_AMOUNT);
    }

    // 测试：多次释放（累计正确）
    function testMultipleReleases() public {
        uint256 startTime = vesting.startTime();
        
        // 第一次释放：第 18 个月
        vm.warp(startTime + CLIFF_DURATION + 6 * ONE_MONTH);
        uint256 firstVested = vesting.vestedAmount();
        vesting.release();
        assertEq(vesting.released(), firstVested);
        assertEq(token.balanceOf(beneficiary), firstVested);
        
        // 第二次释放：第 24 个月
        vm.warp(startTime + CLIFF_DURATION + 12 * ONE_MONTH);
        uint256 secondVested = vesting.vestedAmount();
        vesting.release();
        assertEq(vesting.released(), secondVested);
        assertEq(token.balanceOf(beneficiary), secondVested);
        
        // 第三次释放：第 36 个月（全部）
        vm.warp(startTime + CLIFF_DURATION + VESTING_DURATION);
        vesting.release();
        assertEq(vesting.released(), TOTAL_AMOUNT);
        assertEq(token.balanceOf(beneficiary), TOTAL_AMOUNT);
    }

    // 测试：不能重复释放相同的代币
    function testCannotReleaseTwiceAtSameTime() public {
        // 前进到第 18 个月并释放
        vm.warp(block.timestamp + CLIFF_DURATION + 6 * ONE_MONTH);
        vesting.release();
        
        // 再次尝试释放（同一时间）应该失败
        vm.expectRevert("TokenVesting: no tokens to release");
        vesting.release();
    }

    // 测试：任何人都可以调用 release，但代币只转给 beneficiary
    function testAnyoneCanCallRelease() public {
        vm.warp(block.timestamp + CLIFF_DURATION + 6 * ONE_MONTH);
        
        // 使用不同的地址调用
        address randomCaller = address(0x999);
        vm.prank(randomCaller);
        vesting.release();
        
        // 代币应该转给 beneficiary，不是 caller
        assertGt(token.balanceOf(beneficiary), 0);
        assertEq(token.balanceOf(randomCaller), 0);
    }

    // 测试：查询函数
    function testViewFunctions() public {
        uint256 startTime = vesting.startTime();
        
        // 检查时间点
        assertEq(vesting.cliffEnd(), startTime + CLIFF_DURATION);
        assertEq(vesting.vestingEnd(), startTime + CLIFF_DURATION + VESTING_DURATION);
        
        // 前进到第 18 个月
        vm.warp(block.timestamp + CLIFF_DURATION + 6 * ONE_MONTH);
        
        uint256 vested = vesting.vestedAmount();
        uint256 releasable = vesting.releasableAmount();
        assertEq(vested, releasable); // 还没释放过，两者相等
        
        // 释放后
        vesting.release();
        assertEq(vesting.releasableAmount(), 0); // 没有新的可释放
        assertEq(vesting.vestedAmount(), vested); // 已解锁不变
    }
}