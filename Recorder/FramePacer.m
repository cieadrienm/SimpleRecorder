/*
 FramePacer.m
 Simple

 Copyright 2026 Adrien Mondot.
 All rights reserved.

 Redistribution and use in source and binary forms, with or without
 modification, are permitted provided that the following conditions are met:

 * Redistributions of source code must retain the above copyright
 notice, this list of conditions and the following disclaimer.

 * Redistributions in binary form must reproduce the above copyright
 notice, this list of conditions and the following disclaimer in the
 documentation and/or other materials provided with the distribution.

 THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
 ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDERS BE LIABLE FOR ANY
 DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
 LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
 ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
 SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

#import "FramePacer.h"
#include <math.h>

static const double kStandardRates[] = {24.0, 25.0, 30.0, 50.0, 60.0, 120.0, 240.0};
static const size_t kStandardRateCount = sizeof(kStandardRates) / sizeof(kStandardRates[0]);

@implementation FramePacer {
    double _framesPerSecond;
    BOOL _started;
    double _firstTime;
    double _lastTime;
    double _lastArrival;
    double _prevLastArrival;
    long long _lastSlot;
    double _phaseOffset;
    double _detectedRate;
    double _candidateRate;
    double _rateOrigin;
    long long _rateSlot;
}

- (instancetype)initWithFramesPerSecond:(double)framesPerSecond
{
    return [self initWithFramesPerSecond:framesPerSecond origin:NAN];
}

- (instancetype)initWithFramesPerSecond:(double)framesPerSecond origin:(double)origin
{
    self = [super init];
    if (self)
    {
        _framesPerSecond = MAX(framesPerSecond, 0.0);
        // Nothing kept yet: the first frame can be at time 0, in slot 0
        _lastTime = -1.0;
        _lastArrival = -1.0;
        _prevLastArrival = -1.0;
        _lastSlot = -1;
        if (!isnan(origin))
        {
            _started = YES;
            _firstTime = origin;
        }
    }
    return self;
}

// Closest standard video frame rate if interval matches one within relativeTolerance, 0 otherwise
static double MatchingStandardRate(double interval, double relativeTolerance)
{
    if (interval <= 0.0)
    {
        return 0.0;
    }
    double bestRate = 0.0;
    double bestError = relativeTolerance;
    for (size_t i = 0; i < kStandardRateCount; i++)
    {
        double period = 1.0 / kStandardRates[i];
        double error = fabs(interval - period) / period;
        if (error <= bestError)
        {
            bestError = error;
            bestRate = kStandardRates[i];
        }
    }
    return bestRate;
}

- (BOOL)wouldKeepFrameAtTime:(double)time
{
    return [self decisionForFrameAtTime:time commit:NO].keep;
}

- (FramePacerDecision)decisionForFrameAtTime:(double)time
{
    return [self decisionForFrameAtTime:time commit:YES];
}

- (FramePacerDecision)decisionForFrameAtTime:(double)time commit:(BOOL)commit
{
    double firstTime = _started ? _firstTime : time;
    double elapsed = time - firstTime;
    if (elapsed < 0.0)
    {
        return (FramePacerDecision){NO, 0.0};
    }

    if (_framesPerSecond == 0.0)
    {
        if (_lastArrival < 0.0)
        {
            if (commit)
            {
                _started = YES;
                _firstTime = firstTime;
                _lastArrival = elapsed;
                _lastTime = elapsed;
                _rateOrigin = elapsed;
                _rateSlot = 0;
            }
            return (FramePacerDecision){YES, elapsed};
        }

        double dt = elapsed - _lastArrival;
        if (dt <= 0.0)
        {
            return (FramePacerDecision){NO, 0.0};
        }

        double outTime = elapsed;
        double nextDetectedRate = _detectedRate;
        double nextCandidateRate = _candidateRate;
        double nextRateOrigin = _rateOrigin;
        long long nextRateSlot = _rateSlot;

        if (nextDetectedRate > 0.0)
        {
            double period = 1.0 / nextDetectedRate;
            double expected = nextRateOrigin + (double)(nextRateSlot + 1) / nextDetectedRate;
            if (dt >= 0.60 * period && dt <= 1.40 * period && fabs(elapsed - expected) <= 0.60 * period)
            {
                nextRateSlot += 1;
                outTime = expected;
            }
            else
            {
                nextDetectedRate = 0.0;
            }
        }

        if (nextDetectedRate == 0.0)
        {
            double rate = MatchingStandardRate(dt, 0.12);
            if (rate == 0.0 && _candidateRate > 0.0 && fabs(dt - 1.0 / _candidateRate) * _candidateRate <= 0.25)
            {
                rate = _candidateRate;
            }
            if (rate == 0.0 && _prevLastArrival >= 0.0)
            {
                double avgDt = 0.5 * (elapsed - _prevLastArrival);
                double avgRate = MatchingStandardRate(avgDt, 0.06);
                if (avgRate > 0.0 && dt >= 0.60 / avgRate && dt <= 1.40 / avgRate)
                {
                    rate = avgRate;
                }
            }

            if (rate > 0.0)
            {
                double candidateOut = _lastTime + 1.0 / rate;
                if (fabs(elapsed - candidateOut) <= 0.50 / rate)
                {
                    nextDetectedRate = rate;
                    nextCandidateRate = 0.0;
                    if (_rateSlot == 0 && fabs(_lastTime - _rateOrigin) < 1e-9)
                    {
                        nextRateSlot = 1;
                        outTime = _rateOrigin + 1.0 / rate;
                    }
                    else
                    {
                        nextRateOrigin = _lastTime;
                        nextRateSlot = 1;
                        outTime = candidateOut;
                    }
                }
            }
            else
            {
                nextCandidateRate = MatchingStandardRate(dt, 0.25);
            }
        }

        if (outTime <= _lastTime)
        {
            return (FramePacerDecision){NO, 0.0};
        }

        if (commit)
        {
            _started = YES;
            _firstTime = firstTime;
            _prevLastArrival = _lastArrival;
            _lastArrival = elapsed;
            _lastTime = outTime;
            _detectedRate = nextDetectedRate;
            _candidateRate = nextCandidateRate;
            _rateOrigin = nextRateOrigin;
            _rateSlot = nextRateSlot;
        }
        return (FramePacerDecision){YES, outTime};
    }

    double rawSlot = elapsed * _framesPerSecond;
    long long slot = llround(rawSlot);
    double nextPhaseOffset = _phaseOffset;

    if (_lastSlot < 0)
    {
        nextPhaseOffset = rawSlot - (double)slot;
    }
    else
    {
        double step = (elapsed - _lastArrival) * _framesPerSecond;
        long long nextSlot = _lastSlot + 1;
        double adjustedSlot = rawSlot - _phaseOffset;
        // A source running at the cap whose frames arrive near the boundary between two slots must not
        // jump a slot and drop the next frame when a frame arrives a moment early or late
        if (step >= 0.60 && step <= 1.40 && fabs(adjustedSlot - (double)nextSlot) <= 0.65 && fabs(rawSlot - (double)nextSlot) <= 0.85)
        {
            slot = nextSlot;
            double residual = rawSlot - (double)slot;
            nextPhaseOffset += 0.1 * (residual - nextPhaseOffset);
            if (nextPhaseOffset > 0.45) nextPhaseOffset = 0.45;
            if (nextPhaseOffset < -0.45) nextPhaseOffset = -0.45;
        }
        else if (slot > _lastSlot)
        {
            nextPhaseOffset = rawSlot - (double)slot;
        }
    }

    if (slot <= _lastSlot)
    {
        return (FramePacerDecision){NO, 0.0};
    }
    if (commit)
    {
        _started = YES;
        _firstTime = firstTime;
        _lastSlot = slot;
        _lastArrival = elapsed;
        _phaseOffset = nextPhaseOffset;
    }
    return (FramePacerDecision){YES, slot / _framesPerSecond};
}

@end
