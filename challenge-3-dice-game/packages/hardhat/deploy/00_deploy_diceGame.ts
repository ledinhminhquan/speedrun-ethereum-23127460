import { artifacts, deployScript } from "../rocketh/deploy.js";
import { parseEther, formatEther } from "viem";

export default deployScript(
  async env => {
    const { deployer } = env.namedAccounts;

    const diceGame = await env.deploy("DiceGame", {
      account: deployer,
      artifact: artifacts.DiceGame,
      args: [],
    });

    const getBalance = async () =>
      BigInt(
        (await env.network.provider.request({
          method: "eth_getBalance",
          params: [diceGame.address, "latest"],
        })) as `0x${string}`,
      );

    // env.deploy ignores `value`; fund the contract separately (DiceGame has receive()).
    // DICE_GAME_FUNDING (in ETH) lets a testnet deploy use less faucet ETH; the default is the README's 0.05.
    // Only an empty game is funded, so running `yarn deploy` again does not send the ETH twice.
    if ((await getBalance()) === 0n) {
      await env.tx({
        account: deployer,
        to: diceGame.address,
        value: parseEther(process.env.DICE_GAME_FUNDING || "0.05"),
      });
    }

    console.log("Deployed Dice Game Contract Address", diceGame.address);
    console.log("Deployed Dice Game Contract Balance", formatEther(await getBalance()));
  },
  { tags: ["DiceGame"] },
);
