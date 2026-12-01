/**
* This file is part of ORB-SLAM3
*
* Copyright (C) 2017-2021 Carlos Campos, Richard Elvira, Juan J. Gómez Rodríguez, José M.M. Montiel and Juan D. Tardós, University of Zaragoza.
* Copyright (C) 2014-2016 Raúl Mur-Artal, José M.M. Montiel and Juan D. Tardós, University of Zaragoza.
*
* ORB-SLAM3 is free software: you can redistribute it and/or modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* ORB-SLAM3 is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even
* the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License along with ORB-SLAM3.
* If not, see <http://www.gnu.org/licenses/>.
*
* MODIFIED for the iOS port (see IOS_CHANGES.md): the Pangolin/OpenGL drawing code was
* removed. Only the thread-safe "current camera pose" holder used by Tracking remains; the
* iOS app renders the map itself with Metal.
*/


#ifndef MAPDRAWER_H
#define MAPDRAWER_H

#include "Atlas.h"
#include "Settings.h"

#include <sophus/se3.hpp>
#include <mutex>

namespace ORB_SLAM3
{

class Settings;

class MapDrawer
{
public:
    EIGEN_MAKE_ALIGNED_OPERATOR_NEW
    MapDrawer(Atlas* pAtlas, const string &strSettingPath, Settings* settings);

    Atlas* mpAtlas;

    // Called by Tracking with the latest world->camera transform.
    void SetCurrentCameraPose(const Sophus::SE3f &Tcw);

    // Returns the latest camera->world transform (Twc) and whether one has been set.
    bool GetCurrentCameraPose(Sophus::SE3f &Twc);

private:
    Sophus::SE3f mCameraPose; // Twc
    bool mbHasPose;
    std::mutex mMutexCamera;
};

} //namespace ORB_SLAM

#endif // MAPDRAWER_H
