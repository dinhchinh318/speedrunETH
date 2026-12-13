// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { Lending } from "./Lending.sol";
import { CornDEX } from "./CornDEX.sol";
import { Corn } from "./Corn.sol";

/**
 * @notice For Side quest only
 * @notice Builds a leveraged position by borrowing CORN, swapping it for ETH, and depositing the ETH as collateral.
 */
contract Leverage is Ownable {
    uint256 private constant MAX_LOOPS = 32;

    Lending i_lending;
    CornDEX i_cornDEX;
    Corn i_corn;

    event LeveragedPositionOpened(address user, uint256 loops);
    event LeveragedPositionClosed(address user, uint256 loops);

    constructor(address _lending, address _cornDEX, address _corn) Ownable(msg.sender) {
        i_lending = Lending(_lending);
        i_cornDEX = CornDEX(_cornDEX);
        i_corn = Corn(_corn);
        // Approve DEX and Lending to spend the user's CORN
        i_corn.approve(address(i_cornDEX), type(uint256).max);
        i_corn.approve(address(i_lending), type(uint256).max);
    }

    /**
     * @notice Open a leveraged position, iteratively borrowing CORN, swapping it for ETH, and adding it as collateral
     * @param reserve The ETH threshold at which to deposit the remaining ETH and stop borrowing
     */
    function openLeveragedPosition(uint256 reserve) public payable onlyOwner {
        uint256 loops = 0;
        uint256 balance = address(this).balance;
        while (balance > 0) {
            i_lending.addCollateral{value: balance}();
            if (balance <= reserve || loops == MAX_LOOPS) break;

            uint256 maxDebt = i_lending.getMaxBorrowAmount(i_lending.s_userCollateral(address(this)));
            uint256 debt = i_lending.s_userBorrowed(address(this));
            if (debt >= maxDebt) break;

            uint256 borrowAmount = Math.min(maxDebt - debt, i_corn.balanceOf(address(i_lending)));
            if (borrowAmount == 0) break;

            i_lending.borrowCorn(borrowAmount);
            balance = i_cornDEX.swap(borrowAmount);
            require(balance > 0, "Swap yielded no ETH");
            loops++;
        }
        emit LeveragedPositionOpened(msg.sender, loops);
    }

    /**
     * @notice Repays debt in batches and releases the remaining collateral once the debt is cleared.
     */
    function closeLeveragedPosition() public onlyOwner {
        uint256 loops = 0;
        uint256 debt = i_lending.s_userBorrowed(address(this));
        while (debt > 0 && loops < MAX_LOOPS) {
            uint256 cornBalance = i_corn.balanceOf(address(this));
            if (cornBalance == 0) {
                uint256 ethToSwap = i_lending.getMaxWithdrawableCollateral(address(this));
                if (ethToSwap > 0) {
                    i_lending.withdrawCollateral(ethToSwap);
                } else {
                    ethToSwap = address(this).balance;
                    if (ethToSwap == 0) return;
                }
                cornBalance = i_cornDEX.swap{value: ethToSwap}(ethToSwap);
                require(cornBalance > 0, "Swap yielded no CORN");
            }

            uint256 amountToRepay = Math.min(cornBalance, debt);
            i_lending.repayCorn(amountToRepay);
            debt -= amountToRepay;
            loops++;
        }

        if (debt > 0) return;

        uint256 collateral = i_lending.s_userCollateral(address(this));
        if (collateral > 0) i_lending.withdrawCollateral(collateral);
        uint256 remainingCorn = i_corn.balanceOf(address(this));
        if (remainingCorn > 0) i_cornDEX.swap(remainingCorn);
        emit LeveragedPositionClosed(msg.sender, loops);
    }

    /**
     * @notice Withdraw the ETH from the contract
     */
    function withdraw() public onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No balance to withdraw");
        (bool success, ) = payable(msg.sender).call{value: balance}("");
        require(success, "Failed to send Ether");
    }

    receive() external payable {}
}
