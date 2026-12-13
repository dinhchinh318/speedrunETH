// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import { Lending, IFlashLoanRecipient } from "./Lending.sol";
import { CornDEX } from "./CornDEX.sol";
import { Corn } from "./Corn.sol";

/**
 * @notice For Side quest only
 * @notice This contract is used to liquidate unsafe positions by using a flash loan to borrow CORN to liquidate the position
 * then swapping the returned ETH for CORN for repaying the flash loan
 */
contract FlashLoanLiquidator is IFlashLoanRecipient {
    Lending i_lending;
    CornDEX i_cornDEX;
    Corn i_corn;

    constructor(address _lending, address _cornDEX, address _corn) {
        i_lending = Lending(_lending);
        i_cornDEX = CornDEX(_cornDEX);
        i_corn = Corn(_corn);
        // Approve the lending contract to spend the tokens
        i_corn.approve(address(i_lending), type(uint256).max);
    }

    function executeOperation(uint256 amount, address initiator, address toLiquidate) external override returns (bool) {
        require(msg.sender == address(i_lending), "Only Lending can call the callback");

        uint256 debt = i_lending.s_userBorrowed(toLiquidate);
        require(amount >= debt, "Flash loan is smaller than the debt");
        uint256 ethBefore = address(this).balance;
        i_lending.liquidate(toLiquidate);

        uint256 ethReserves = address(i_cornDEX).balance;
        uint256 tokenReserves = i_corn.balanceOf(address(i_cornDEX));
        uint256 requiredETHInput = i_cornDEX.calculateXInput(debt, ethReserves, tokenReserves);
        require(requiredETHInput <= address(this).balance - ethBefore, "Liquidation cannot cover repayment");

        i_cornDEX.swap{value: requiredETHInput}(requiredETHInput);

        uint256 profit = address(this).balance - ethBefore;
        if (profit > 0) {
            (bool success, ) = payable(initiator).call{value: profit}("");
            require(success, "Failed to send ETH back to initiator");
        }

        return true;
    }

    receive() external payable {}
}
