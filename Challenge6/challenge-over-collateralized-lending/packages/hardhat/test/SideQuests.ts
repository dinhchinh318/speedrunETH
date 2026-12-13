import { expect } from "chai";
import { parseEther } from "ethers";
import { network } from "hardhat";
import type { Corn, CornDEX, FlashLoanLiquidator, Lending, Leverage } from "../types/ethers-contracts/index.js";

async function deployFixture() {
  const { ethers } = await network.create();
  const [deployer, user] = await ethers.getSigners();
  const corn = (await ethers.deployContract("Corn")) as unknown as Corn;
  const dex = (await ethers.deployContract("CornDEX", [corn.target])) as unknown as CornDEX;
  const lending = (await ethers.deployContract("Lending", [dex.target, corn.target])) as unknown as Lending;

  const liquidity = parseEther("1000000");
  await corn.mintTo(deployer.address, liquidity);
  await corn.approve(dex.target, liquidity);
  await dex.init(liquidity, { value: parseEther("1000") });
  await corn.mintTo(lending.target, liquidity);

  const args = [lending.target, dex.target, corn.target];
  const liquidator = (await ethers.deployContract("FlashLoanLiquidator", args)) as unknown as FlashLoanLiquidator;
  const leverage = (await ethers.deployContract("Leverage", args)) as unknown as Leverage;

  return { ethers, deployer, user, corn, dex, lending, liquidator, leverage };
}

describe("Lending side quests", function () {
  it("quotes the exact safe withdrawal limit", async function () {
    const { lending, user } = await deployFixture();
    await lending.connect(user).addCollateral({ value: parseEther("10") });
    await lending.connect(user).borrowCorn(parseEther("5000"));

    const maxWithdraw = await lending.getMaxWithdrawableCollateral(user.address);
    expect(maxWithdraw).to.be.gt(0n);
    await expect(lending.connect(user).withdrawCollateral(maxWithdraw + 1n)).to.be.revertedWithCustomError(
      lending,
      "Lending__UnsafePositionRatio",
    );
    await lending.connect(user).withdrawCollateral(maxWithdraw);
    expect(await lending.getMaxWithdrawableCollateral(user.address)).to.equal(0n);
  });

  it("restricts the flash loan callback to Lending", async function () {
    const { liquidator, user } = await deployFixture();
    await expect(liquidator.connect(user).executeOperation(0n, user.address, user.address)).to.be.revertedWith(
      "Only Lending can call the callback",
    );
  });

  it("settles a flash loan liquidation and preserves the receiver's previous ETH balance", async function () {
    const { ethers, deployer, user, corn, dex, lending, liquidator } = await deployFixture();
    const debt = parseEther("5000");
    await lending.connect(user).addCollateral({ value: parseEther("10") });
    await lending.connect(user).borrowCorn(debt);

    const marketTrade = parseEther("300");
    await dex.swap(marketTrade, { value: marketTrade });
    expect(await lending.isLiquidatable(user.address)).to.equal(true);
    expect(await lending.getMaxWithdrawableCollateral(user.address)).to.equal(0n);

    const originalEth = parseEther("1");
    await deployer.sendTransaction({ to: liquidator.target, value: originalEth });
    const poolBalance = await corn.balanceOf(lending.target);
    await expect(lending.flashLoan(liquidator.target, debt + 1n, user.address)).to.emit(lending, "Liquidation");

    expect(await lending.s_userBorrowed(user.address)).to.equal(0n);
    expect(await corn.balanceOf(lending.target)).to.equal(poolBalance + debt);
    expect(await ethers.provider.getBalance(liquidator.target)).to.equal(originalEth);
  });

  it("assigns Leverage ownership and lets the owner open and close a position", async function () {
    const { ethers, deployer, user, lending, leverage } = await deployFixture();
    expect(await leverage.owner()).to.equal(deployer.address);
    await expect(leverage.connect(user).openLeveragedPosition(0n, { value: parseEther("1") }))
      .to.be.revertedWithCustomError(leverage, "OwnableUnauthorizedAccount")
      .withArgs(user.address);

    await leverage.openLeveragedPosition(parseEther("0.85"), { value: parseEther("1") });
    expect(await lending.s_userBorrowed(leverage.target)).to.be.gt(0n);
    await expect(leverage.closeLeveragedPosition()).to.emit(leverage, "LeveragedPositionClosed");
    expect(await lending.s_userBorrowed(leverage.target)).to.equal(0n);
    expect(await lending.s_userCollateral(leverage.target)).to.equal(0n);
    expect(await ethers.provider.getBalance(leverage.target)).to.be.gt(0n);
  });
});
