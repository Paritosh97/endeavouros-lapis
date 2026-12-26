#include <algorithm>
#include <cctype>

#include <QByteArray>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QHash>
#include <QSet>
#include <QString>
#include <QStringLiteral>
#include <QVariant>

#include <KPluginFactory>
#include <systemstats/SensorContainer.h>
#include <systemstats/SensorObject.h>
#include <systemstats/SensorPlugin.h>
#include <systemstats/SensorProperty.h>

using namespace Qt::StringLiterals;

namespace
{

qint64 readIntFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return -1;
    }
    bool ok = false;
    const qint64 val = f.readAll().trimmed().toLongLong(&ok);
    return ok ? val : -1;
}

quint64 parseLeadingUint64(const QByteArray &value)
{
    const QByteArray trimmed = value.trimmed();
    int end = 0;
    while (end < trimmed.size() && std::isdigit(static_cast<unsigned char>(trimmed[end]))) {
        ++end;
    }
    if (end == 0) {
        return 0;
    }
    bool ok = false;
    const quint64 v = trimmed.left(end).toULongLong(&ok);
    return ok ? v : 0;
}

struct MsmClientSample {
    quint64 engineNs = 0;
    quint64 totalMemBytes = 0;
    quint64 residentMemBytes = 0;
};

QHash<QByteArray, MsmClientSample> sampleMsmClients()
{
    QHash<QByteArray, MsmClientSample> clients;

    QDir procDir(u"/proc"_s);
    const QStringList pidEntries = procDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);

    for (const QString &pidName : pidEntries) {
        bool isPid = !pidName.isEmpty();
        for (QChar ch : pidName) {
            if (!ch.isDigit()) {
                isPid = false;
                break;
            }
        }
        if (!isPid) {
            continue;
        }

        const QString fdinfoPath = u"/proc/"_s + pidName + u"/fdinfo"_s;
        QDir fdinfoDir(fdinfoPath);
        const QStringList fdEntries = fdinfoDir.entryList(QDir::Files);
        for (const QString &fdName : fdEntries) {
            QFile f(fdinfoPath + u'/' + fdName);
            if (!f.open(QIODevice::ReadOnly)) {
                continue;
            }
            const QByteArray data = f.readAll();
            if (!data.contains("drm-driver:\tmsm")) {
                continue;
            }

            QByteArray clientId;
            MsmClientSample sample;

            const QList<QByteArray> lines = data.split('\n');
            for (const QByteArray &line : lines) {
                const int colon = line.indexOf(':');
                if (colon <= 0) {
                    continue;
                }
                const QByteArray key = line.left(colon).trimmed();
                const QByteArray val = line.mid(colon + 1).trimmed();
                if (key == "drm-client-id") {
                    clientId = val;
                } else if (key == "drm-engine-gpu") {
                    sample.engineNs = parseLeadingUint64(val);
                } else if (key == "drm-total-memory") {
                    sample.totalMemBytes = parseLeadingUint64(val) * 1024ULL;
                } else if (key == "drm-resident-memory") {
                    sample.residentMemBytes = parseLeadingUint64(val) * 1024ULL;
                }
            }

            if (!clientId.isEmpty() && !clients.contains(clientId)) {
                clients.insert(clientId, sample);
            }
        }
    }

    return clients;
}

QStringList findGpuThermalZones()
{
    QStringList paths;
    QDir thermalDir(u"/sys/class/thermal"_s);
    const QStringList zones = thermalDir.entryList({u"thermal_zone*"_s}, QDir::Dirs);
    for (const QString &zone : zones) {
        const QString base = u"/sys/class/thermal/"_s + zone;
        QFile typeFile(base + u"/type"_s);
        if (!typeFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
        const QByteArray type = typeFile.readAll().trimmed();
        if (type.startsWith("gpuss") && type.endsWith("-thermal")) {
            paths.append(base + u"/temp"_s);
        }
    }
    return paths;
}

} // namespace

class AdrenoGpuPlugin : public KSysGuard::SensorPlugin
{
    Q_OBJECT

public:
    AdrenoGpuPlugin(QObject *parent, const QVariantList &args)
        : SensorPlugin(parent, args)
        , m_thermalPaths(findGpuThermalZones())
    {
        m_devfreqBase = u"/sys/class/devfreq/3d00000.gpu"_s;
        if (!QDir(m_devfreqBase).exists()) {
            return;
        }

        const qint64 maxFreqHz = readIntFile(m_devfreqBase + u"/max_freq"_s);
        const double maxFreqMHz = maxFreqHz > 0 ? (static_cast<double>(maxFreqHz) / 1e6) : 0.0;

        m_container = new KSysGuard::SensorContainer(u"gpu"_s, u"GPU"_s, this);

        m_allObj = new KSysGuard::SensorObject(u"all"_s, u"All GPUs"_s, m_container);
        m_allUsage = new KSysGuard::SensorProperty(u"usage"_s, u"Total Usage"_s, 0.0, m_allObj);
        m_allUsage->setShortName(u"Usage"_s);
        m_allUsage->setUnit(KSysGuard::UnitPercent);
        m_allUsage->setVariantType(QVariant::Double);
        m_allUsage->setMin(0);
        m_allUsage->setMax(100);

        m_allUsedMem = new KSysGuard::SensorProperty(u"usedVram"_s, u"Total Memory Used"_s, 0ULL, m_allObj);
        m_allUsedMem->setShortName(u"Memory Used"_s);
        m_allUsedMem->setUnit(KSysGuard::UnitByte);
        m_allUsedMem->setVariantType(QVariant::ULongLong);
        m_allUsedMem->setMin(0);

        m_allTotalMem = new KSysGuard::SensorProperty(u"totalVram"_s, u"Total Memory Allocated"_s, 0ULL, m_allObj);
        m_allTotalMem->setShortName(u"Total Memory"_s);
        m_allTotalMem->setUnit(KSysGuard::UnitByte);
        m_allTotalMem->setVariantType(QVariant::ULongLong);
        m_allTotalMem->setMin(0);

        m_gpuObj = new KSysGuard::SensorObject(u"gpu0"_s, u"Adreno 750"_s, m_container);
        m_gpuName = new KSysGuard::SensorProperty(u"name"_s, u"Name"_s, u"Adreno 750"_s, m_gpuObj);
        m_gpuName->setVariantType(QVariant::String);

        m_gpuUsage = new KSysGuard::SensorProperty(u"usage"_s, u"Usage"_s, 0.0, m_gpuObj);
        m_gpuUsage->setUnit(KSysGuard::UnitPercent);
        m_gpuUsage->setVariantType(QVariant::Double);
        m_gpuUsage->setMin(0);
        m_gpuUsage->setMax(100);

        m_gpuFreq = new KSysGuard::SensorProperty(u"coreFrequency"_s, u"Core Frequency"_s, 0.0, m_gpuObj);
        m_gpuFreq->setShortName(u"Frequency"_s);
        m_gpuFreq->setUnit(KSysGuard::UnitMegaHertz);
        m_gpuFreq->setVariantType(QVariant::Double);
        m_gpuFreq->setMin(0);
        if (maxFreqMHz > 0.0) {
            m_gpuFreq->setMax(maxFreqMHz);
        }

        m_gpuTemp = new KSysGuard::SensorProperty(u"temperature"_s, u"Temperature"_s, 0.0, m_gpuObj);
        m_gpuTemp->setUnit(KSysGuard::UnitCelsius);
        m_gpuTemp->setVariantType(QVariant::Double);
        m_gpuTemp->setMin(0);
        m_gpuTemp->setMax(105);

        m_gpuUsedMem = new KSysGuard::SensorProperty(u"usedVram"_s, u"Memory Used"_s, 0ULL, m_gpuObj);
        m_gpuUsedMem->setUnit(KSysGuard::UnitByte);
        m_gpuUsedMem->setVariantType(QVariant::ULongLong);
        m_gpuUsedMem->setMin(0);

        m_gpuTotalMem = new KSysGuard::SensorProperty(u"totalVram"_s, u"Total Memory"_s, 0ULL, m_gpuObj);
        m_gpuTotalMem->setUnit(KSysGuard::UnitByte);
        m_gpuTotalMem->setVariantType(QVariant::ULongLong);
        m_gpuTotalMem->setMin(0);

        addContainer(m_container);

        m_prevClients = sampleMsmClients();
        m_timer.start();
    }

    QString providerName() const override
    {
        return u"adreno_gpu"_s;
    }

    void update() override
    {
        if (!m_container) {
            return;
        }

        const bool anySubscribed =
            m_allUsage->isSubscribed() || m_allUsedMem->isSubscribed() || m_allTotalMem->isSubscribed()
            || m_gpuUsage->isSubscribed() || m_gpuFreq->isSubscribed() || m_gpuTemp->isSubscribed()
            || m_gpuUsedMem->isSubscribed() || m_gpuTotalMem->isSubscribed();

        if (!anySubscribed) {
            return;
        }

        const qint64 elapsedNs = m_timer.nsecsElapsed();
        const bool haveElapsed = elapsedNs > 50'000'000LL; // >= 50 ms
        if (haveElapsed) {
            m_timer.restart();
        }

        const QHash<QByteArray, MsmClientSample> current = sampleMsmClients();
        quint64 totalMem = 0;
        quint64 residentMem = 0;
        quint64 deltaEngineNs = 0;

        for (auto it = current.cbegin(); it != current.cend(); ++it) {
            totalMem += it.value().totalMemBytes;
            residentMem += it.value().residentMemBytes;
            if (haveElapsed) {
                auto prevIt = m_prevClients.constFind(it.key());
                if (prevIt != m_prevClients.cend() && it.value().engineNs >= prevIt.value().engineNs) {
                    deltaEngineNs += (it.value().engineNs - prevIt.value().engineNs);
                }
            }
        }

        double usagePct = m_lastUsage;
        if (haveElapsed) {
            usagePct = std::clamp((static_cast<double>(deltaEngineNs) * 100.0) / static_cast<double>(elapsedNs), 0.0, 100.0);
            m_lastUsage = usagePct;
            m_prevClients = current;
        }

        const qint64 curFreqHz = readIntFile(m_devfreqBase + u"/cur_freq"_s);
        const double curFreqMHz = curFreqHz > 0 ? (static_cast<double>(curFreqHz) / 1e6) : 0.0;

        double maxTempC = 0.0;
        for (const QString &tPath : m_thermalPaths) {
            const qint64 milliC = readIntFile(tPath);
            if (milliC > 0) {
                maxTempC = std::max(maxTempC, static_cast<double>(milliC) / 1000.0);
            }
        }

        m_allUsage->setValue(usagePct);
        m_allUsedMem->setValue(residentMem);
        m_allTotalMem->setValue(totalMem);

        m_gpuUsage->setValue(usagePct);
        m_gpuFreq->setValue(curFreqMHz);
        m_gpuTemp->setValue(maxTempC);
        m_gpuUsedMem->setValue(residentMem);
        m_gpuTotalMem->setValue(totalMem);
    }

private:
    QString m_devfreqBase;
    QStringList m_thermalPaths;
    KSysGuard::SensorContainer *m_container = nullptr;
    KSysGuard::SensorObject *m_allObj = nullptr;
    KSysGuard::SensorProperty *m_allUsage = nullptr;
    KSysGuard::SensorProperty *m_allUsedMem = nullptr;
    KSysGuard::SensorProperty *m_allTotalMem = nullptr;
    KSysGuard::SensorObject *m_gpuObj = nullptr;
    KSysGuard::SensorProperty *m_gpuName = nullptr;
    KSysGuard::SensorProperty *m_gpuUsage = nullptr;
    KSysGuard::SensorProperty *m_gpuFreq = nullptr;
    KSysGuard::SensorProperty *m_gpuTemp = nullptr;
    KSysGuard::SensorProperty *m_gpuUsedMem = nullptr;
    KSysGuard::SensorProperty *m_gpuTotalMem = nullptr;

    QElapsedTimer m_timer;
    QHash<QByteArray, MsmClientSample> m_prevClients;
    double m_lastUsage = 0.0;
};

K_PLUGIN_CLASS_WITH_JSON(AdrenoGpuPlugin, "adreno_plugin.json")

#include "adreno_plugin.moc"
