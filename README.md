# Hermes Agent on Amazon Bedrock: Setup Guide

This guide accompanies SUP231, *Personal AI agents that learn: Building with Hermes Agent on AWS*, at AWS re:Invent 2026. It walks you through installing the Hermes desktop app and connecting it to Amazon Bedrock with a free, temporary AWS environment.

You'll need a Mac or Windows laptop. Do section 1 before the panel starts: the Hermes install downloads a lot and runs while the panel is on. Section 2 picks up after the panel.

## 1. Before the Panel

1. Open the [Workshops page in AWS Builder Center](https://builder.aws.com/build/workshops?tab=discover&q=building+with).

   ![AWS Builder Center Workshops page](images/01-builder-center-workshops.png)

2. Find **Building with Amazon Bedrock featuring Claude Code, Kiro, AgentCore, and Strands Agents** and choose **Request free sandbox environment**.

   ![Request free sandbox environment](images/02-request-sandbox.png)

   ![Building with Amazon Bedrock workshop](images/03-bedrock-workshop.png)

3. Sign in to AWS Workshop Studio with a one-time password or your AWS Builder ID.

   ![AWS Workshop Studio sign-in](images/04-workshop-studio-sign-in.png)

4. Review the event details and the terms and conditions.

   ![Review and join](images/05-review-and-join.png)

5. Check **I agree with the Terms and Conditions** and choose **Join event**. Keep this tab open, since you'll get your credentials from it in section 2.

   ![Agree and join the event](images/06-agree-and-join.png)

6. Download the Hermes desktop app from [hermes-agent.nousresearch.com](https://hermes-agent.nousresearch.com/). On macOS, open the download and drag **Hermes.app** into **Applications**. On Windows, run the installer.

   ![Drag Hermes.app into Applications](images/09-drag-to-applications.png)

7. Open Hermes and choose **Install Hermes**.

   ![Install Hermes](images/10-install-hermes.png)

   Hermes works through nine setup steps in the background. This takes a few minutes.

   ![Install progress](images/11-install-progress.png)

   Leave the install running and enjoy the panel. We'll do section 2 together afterward.

## 2. After the Panel

1. When you see **Hermes is ready**, choose **Launch Hermes**.

   ![Hermes is ready](images/12-hermes-is-ready.png)

2. Hermes asks you to connect a model provider. Choose **I'll choose a provider later**, since the next steps connect Bedrock.

   ![Choose a provider later](images/13-choose-provider-later.png)

3. Open a new Terminal window on macOS, or a new PowerShell window on Windows. It has to be a window you opened after the install finished, so the `hermes` command is on your path.

4. In Workshop Studio, under **AWS account access**, choose **Get AWS CLI credentials**. Copy the credentials block for your terminal, paste it into the window and press Enter.

   ![Get AWS CLI credentials](images/07-get-cli-credentials.png)

   ![Copy the credentials](images/08-copy-credentials.png)

5. Save the credentials into Hermes. The script copies them from your terminal into the Amazon Bedrock section of Hermes's settings file, sets Claude Sonnet 4.6 on Bedrock as the model, and restarts Hermes's background service. If your credentials don't include a region, it uses `us-east-1` and tells you so.

   macOS or Linux:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/JoeDo/hermes-agent-bedrock-setup/main/scripts/save-hermes-aws.sh | sh
   ```

   Windows PowerShell:

   ```powershell
   irm https://raw.githubusercontent.com/JoeDo/hermes-agent-bedrock-setup/main/scripts/save-hermes-aws.ps1 | iex
   ```

   To read a script before you run it, download it instead. Open [`save-hermes-aws.sh`](scripts/save-hermes-aws.sh) or [`save-hermes-aws.ps1`](scripts/save-hermes-aws.ps1) and choose **Download raw file**. Then run it from the same window:

   ```sh
   sh ~/Downloads/save-hermes-aws.sh
   ```

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\Downloads\save-hermes-aws.ps1"
   ```

6. Back in Hermes, check that the model menu in the message box shows **Us.Anthropic.Claude Sonnet 4 6** under **AWS Bedrock**. If it doesn't, open the menu, type `sonnet` and choose it.

   ![Pick Claude Sonnet 4.6 on Bedrock](images/14-pick-sonnet.png)

7. Send Hermes a message. If it answers, you've successfully set up Hermes Agent!

## When Your Credentials Expire

Workshop credentials are temporary. When they expire, Hermes reports an expired-token error. Repeat steps 4 and 5 of section 2 to save a fresh set.

Your skills, memory and sessions stay in Hermes's home folder (`~/.hermes` on macOS, `%LOCALAPPDATA%\hermes` on Windows) after the workshop environment ends. To keep using Hermes, set up Bedrock access in your own AWS account and point Hermes at it with `hermes model`. If you sign in with a named AWS profile, you can instead set it in a new window and run the script from step 5 of section 2 again:

```sh
export AWS_PROFILE=your-profile
```

```powershell
$env:AWS_PROFILE = 'your-profile'
```

Hermes then reads credentials from that profile in `~/.aws` each time, so you don't need to save them again when they refresh. For an AWS SSO profile, run `aws sso login` when its session expires.

## Troubleshooting

| Error | Fix |
| --- | --- |
| `The 'anthropic' package is required for the Bedrock provider` | Run `hermes pm install --extra anthropic --extra bedrock`, then `hermes gateway restart --detach`. |
| `Bedrock auth is refused for this profile` | Hermes doesn't have your credentials yet. Run step 5 of section 2. |
| `ExpiredToken` or `security token included in the request is expired` | See [When your credentials expire](#when-your-credentials-expire). |
| The script asks you to set `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, or `AWS_PROFILE` | Paste the credentials block into the same window you run the script from, or set `AWS_PROFILE` in that window. |
| `no region found; defaulting to us-east-1` from the script | Nothing to do if your models are in `us-east-1`. Otherwise set your region in the same window (`export AWS_REGION=us-west-2` on macOS, `$env:AWS_REGION = 'us-west-2'` on Windows) and run the script again. |
| `AWS_PROFILE=... is not a profile in your AWS config` from the script | Check the name against `aws configure list-profiles`. |
| `AWS_BEARER_TOKEN_BEDROCK is set ... and takes priority` from the script | Delete the `AWS_BEARER_TOKEN_BEDROCK` line from Hermes's settings file (`hermes config env-path` prints where it is), then run the script again. |

Run `hermes doctor` for a full check of your setup.
