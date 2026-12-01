import SwiftUI
import HoldlineCore

struct LabView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        let meta = model.meta
        let now = model.now
        ScrollView {
            VStack(spacing: 14) {
                ScreenHeader(title: "Arcanum") {
                    HStack(spacing: 8) {
                        BalancePill(currency: .scrap, amount: meta.save.scrap)
                        BalancePill(currency: .gems, amount: Double(meta.save.gems))
                    }
                }
                Text("Research runs in real time, even while the app is closed.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)

                if meta.clockMovedBack(now) {
                    Label("Your device clock moved back. Timers pause until it catches up.", systemImage: "clock.badge.exclamationmark")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.coins)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .panel()
                        .padding(.horizontal, 16)
                }

                if model.tutorial == .openLab {
                    HintBubble(text: "Start Unlock Archers. Research keeps running when the app is closed.", systemImage: "arrow.down")
                        .padding(.horizontal, 16)
                }

                VStack(spacing: 10) {
                    ForEach(0..<meta.researchSlotCount, id: \.self) { index in
                        if index < meta.save.researchJobs.count {
                            RunningJobRow(job: meta.save.researchJobs[index])
                        } else {
                            HStack {
                                Image(systemName: "square.dashed")
                                    .foregroundStyle(Theme.tertiaryText)
                                Text("Empty slot. Pick a project below.")
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .foregroundStyle(Theme.secondaryText)
                                Spacer()
                            }
                            .padding(14)
                            .panel()
                        }
                    }
                    if let price = meta.nextSlotPrice {
                        Button {
                            model.buyResearchSlot()
                        } label: {
                            HStack {
                                Image(systemName: "plus.square.fill")
                                Text("Add a research slot")
                                Spacer()
                                CurrencyLabel(.gems, price, size: 14)
                            }
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .padding(14)
                            .panel()
                        }
                        .buttonStyle(.plain)
                        .disabled(meta.save.gems < price)
                    }
                }
                .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Projects")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .padding(.top, 6)
                    ForEach(ResearchKind.allCases, id: \.self) { kind in
                        ResearchRow(kind: kind, highlighted: model.tutorial == .openLab && kind == .unlockArchers)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct RunningJobRow: View {
    @Environment(AppModel.self) var model
    let job: ResearchJob

    var body: some View {
        let meta = model.meta
        let left = meta.secondsLeft(job, now: model.now)
        let total = max(1, job.endsAt.timeIntervalSince(job.startedAt))
        let cost = meta.speedUpCost(job.kind, now: model.now) ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: job.kind.symbol)
                    .foregroundStyle(Theme.teal)
                Text(job.kind.name)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Text(verbatim: DurationText.format(left))
                    .font(Theme.number(15, weight: .bold))
                    .foregroundStyle(Theme.text)
            }
            ProgressBar(value: 1 - left / total, color: Theme.teal, height: 8)
            HStack {
                Text("Finishes even if you close the app.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button {
                    model.speedUp(job.kind)
                } label: {
                    if cost == 0 {
                        Text("Finish free")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    } else {
                        HStack(spacing: 4) {
                            Text("Finish")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                            CurrencyLabel(.gems, cost, size: 13)
                        }
                    }
                }
                .buttonStyle(PriceButtonStyle())
                .disabled(cost > meta.save.gems)
            }
        }
        .padding(14)
        .panel(highlighted: true)
    }
}

private struct ResearchRow: View {
    @Environment(AppModel.self) var model
    let kind: ResearchKind
    let highlighted: Bool

    var body: some View {
        let meta = model.meta
        let def = model.balance.researchDef(kind)
        let status = meta.researchStatus(kind)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(status == .locked ? Theme.tertiaryText : Theme.teal)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelRaised))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(kind.name)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    if def.isRepeatable {
                        Text("Lv \(meta.researchLevel(kind))")
                            .font(Theme.number(11, weight: .bold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Text(kind.detail)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if status == .locked {
                    Text(requirementText(def.requirement))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.coins.opacity(0.85))
                } else if status == .available {
                    Label(DurationText.format(meta.researchDuration(kind)), systemImage: "clock")
                        .font(Theme.number(12, weight: .semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            Spacer(minLength: 4)
            trailing(status: status)
        }
        .padding(12)
        .panel(highlighted: highlighted)
        .opacity(status == .locked ? 0.7 : 1)
    }

    @ViewBuilder
    private func trailing(status: ResearchStatus) -> some View {
        switch status {
        case .done, .maxed:
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 22))
                .foregroundStyle(Theme.success)
                .frame(minWidth: 86)
                .accessibilityLabel(Text("Done"))
        case .running:
            Text("Running")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.teal)
                .frame(minWidth: 86)
        case .locked:
            Image(systemName: "lock.fill")
                .foregroundStyle(Theme.tertiaryText)
                .frame(minWidth: 86)
                .accessibilityLabel(Text("Locked"))
        case .available:
            Button {
                model.startResearch(kind)
            } label: {
                CurrencyLabel(.scrap, model.meta.researchCost(kind), size: 14)
            }
            .buttonStyle(PriceButtonStyle())
            .disabled(model.meta.save.scrap + 0.0001 < model.meta.researchCost(kind))
            .accessibilityLabel(Text("Start \(String(localized: kind.name))"))
            .accessibilityIdentifier("research.\(kind.rawValue)")
        }
    }

    private func requirementText(_ requirement: Requirement) -> String {
        switch requirement.type {
        case .none: return ""
        case .runs: return String(localized: "Finish your first run")
        case .research:
            let name = requirement.research.map { String(localized: $0.name) } ?? ""
            return String(localized: "Needs \(name)")
        case .bestWave: return String(localized: "Reach wave \(requirement.value ?? 0)")
        case .workshopAtCap: return String(localized: "Max out any forge upgrade")
        }
    }
}
