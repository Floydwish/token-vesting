// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * TokenVesting - 代币线性解锁合约
 * 实现带 Cliff 期的线性代币解锁功能
 * 设计思路参考 OpenZeppelin 的 VestingWallet 合约
 *  * OZ VestingWallet 的特点：
 * - 支持 ETH 和多种 ERC20 代币
 * - 从起始时间就开始线性释放（无 Cliff）
 * - 使用 mapping 管理多种代币的释放记录
 * - 继承 Context 和 Ownable
 * 
 * 本合约的简化：
 * - 只支持单一 ERC20 代币
 * - 添加 12 个月的 Cliff 期
 * - 使用 immutable 变量优化 Gas（部署后不可变）
 * - 没有继承，减少复杂度
 * - 只使用 SafeERC20 保证转账安全
 * 
 * 安全考虑：
 * - 使用 SafeERC20 处理不规范的 ERC20 代币（如 USDT）
 * - 遵循 CEI 模式（Checks-Effects-Interactions）防止重入
 * - Solidity 0.8+ 自带溢出保护
 * - 所有关键参数使用 immutable，部署后不可修改
 */

 contract TokenVesting {
    using SafeERC20 for IERC20;

    // ============ 状态变量 ============

    // 受益人地址（代币接收者）
    address public immutable beneficiary;
    
    // 锁定的 ERC20 代币合约地址
    IERC20 public immutable token;
    
    // 解锁开始时间（合约部署时间）
    uint256 public immutable startTime;
    
    // 总锁定金额（100 万代币）
    uint256 public immutable totalAmount;
    
    // 已释放金额
    uint256 public released;

    // ============ 常量 ============

    // Cliff 期时长：12 个月
    // 1 个月 = 30 天，便于计算和测试
    uint256 private constant CLIFF_DURATION = 12 * 30 days;
    
    // 线性释放期时长：24 个月
    uint256 private constant VESTING_DURATION = 24 * 30 days;

    // ============ 事件 ============

    // 代币释放事件
    event TokensReleased(uint256 amount, uint256 timestamp);

    // 合约初始化事件
    event VestingInitialized(
        address indexed beneficiary,
        address indexed token,
        uint256 totalAmount,
        uint256 startTime
    );

    // ============ 构造函数 ============

    /**
     * 部署合约并初始化参数
     * 
     * 参数说明：
     * _beneficiary - 受益人地址
     * _token - 要锁定的 ERC20 代币地址
     * _totalAmount - 总锁定金额
     * 
     * 部署流程：
     * 1. 部署者需要先 approve 足够的代币给本合约
     * 2. 构造函数会自动将代币转入合约
     * 3. 开始计时，12 个月后进入线性释放期
     * 
     * OZ VestingWallet 的对比：
     * - OZ 需要手动转入代币，本合约在构造函数中自动转入
     * - OZ 的 start 时间可自定义，本合约固定为部署时间
     */

    constructor(
        address _beneficiary, // 受益人
        address _token,
        uint256 _totalAmount
    ) {
        // 检查受益人地址
        require(_beneficiary != address(0), "TokenVesting: beneficiary is zero address");
        
        // 检查 token 地址
        require(_token != address(0), "TokenVesting: token is zero address");
        
        // 检查金额
        require(_totalAmount > 0, "TokenVesting: amount is zero");

        beneficiary = _beneficiary;
        token = IERC20(_token);
        totalAmount = _totalAmount;
        startTime = block.timestamp;
        released = 0;

        // 将代币从部署者转入合约
        // 使用 SafeERC20 确保转账安全（处理返回值不规范的代币）
        token.safeTransferFrom(msg.sender, address(this), _totalAmount);

        // 线性解锁初始化事件
        emit VestingInitialized(_beneficiary, _token, _totalAmount, startTime);
    }

    /**释放代币
     * 释放当前已解锁的代币给受益人
     * 
     * 任何人都可以调用此函数，但代币只会转给 beneficiary
     * 这是 OZ VestingWallet 的标准做法，好处：
     * - 受益人可以自己调用
     * - 第三方也可以帮忙触发释放（如自动化服务）
     * - Gas 费可以由任何人支付
     * 
     * 安全性通过 CEI 模式保证：
     * 1. Checks: 检查是否有可释放金额
     * 2. Effects: 先更新 released 状态
     * 3. Interactions: 最后才进行外部调用（转账）
     */
    function release() external {
        uint256 vested = _vestedAmount();
        uint256 releasable = vested - released;
        
        require(releasable > 0, "TokenVesting: no tokens to release");

        // CEI 模式：先更新状态，再转账
        released += releasable;
        
        // 使用 SafeERC20 安全转账
        token.safeTransfer(beneficiary, releasable);

        emit TokensReleased(releasable, block.timestamp);
    }

    // 查询当前可领取的代币数量
    function releasableAmount() public view returns (uint256) {
        return _vestedAmount() - released;
    }

    // 查询当前已解锁的总代币数量（包括已领取的）
    function vestedAmount() public view returns (uint256) {
        return _vestedAmount();
    }

    // 查询合约当前的代币余额
    function contractBalance() public view returns (uint256) {
        return token.balanceOf(address(this));
    }

    // 获取 Cliff 结束时间
    function cliffEnd() public view returns (uint256) {
        return startTime + CLIFF_DURATION;
    }

    // 获取完全解锁时间
    function vestingEnd() public view returns (uint256) {
        return startTime + CLIFF_DURATION + VESTING_DURATION;
    }


    /**已解锁代币总量
     * 计算在给定时间点已解锁的代币总量
     * 
     * 解锁逻辑：
     * 1. 前 12 个月（Cliff 期）：解锁 0
     * 2. 第 13-36 个月：线性解锁，每月 1/24
     * 3. 36 个月后：全部解锁
     * 
     * 计算公式（Cliff 期后）：
     * vestedAmount = totalAmount * (当前时间 - Cliff结束时间) / 线性释放时长
     * 
     * OZ VestingWallet 的计算：
     * - 从 start 就开始线性释放
     * - vestedAmount = totalAmount * (current - start) / duration
     * - 本合约通过调整起始时间实现 Cliff
     */
    function _vestedAmount() private view returns (uint256) {

        // 当前时间：当前区块时间戳
        uint256 currentTime = block.timestamp;

        // cliff 结束时间
        uint256 cliffEndTime = startTime + CLIFF_DURATION;

        // 完全解锁的时间点
        uint256 vestingEndTime = cliffEndTime + VESTING_DURATION;

        // Cliff 期内，解锁金额为 0
        if (currentTime < cliffEndTime) {
            return 0;
        }
        
        // 超过结束时间，全部解锁
        if (currentTime >= vestingEndTime) {
            return totalAmount;
        }

        // 线性释放期：从 Cliff 结束开始计算
        // 计算从 Cliff 结束后经过的时间
        uint256 timeAfterCliff = currentTime - cliffEndTime;
        
        // 按比例计算已解锁金额
        // 注意：先乘后除，避免精度损失
        return (totalAmount * timeAfterCliff) / VESTING_DURATION;
    }


 }