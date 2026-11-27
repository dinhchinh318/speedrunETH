import { artifacts, deployScript } from "../rocketh/deploy.js";

export default deployScript(
  async env => {
    const diceGame = env.get("DiceGame");
    const riggedRoll = await env.deploy("RiggedRoll", {
      account: env.namedAccounts.deployer,
      artifact: artifacts.RiggedRoll,
      args: [diceGame.address],
    });

    console.log("Deployed Rigged Roll Contract Address", riggedRoll.address);
  },
  { tags: ["RiggedRoll"] },
);
